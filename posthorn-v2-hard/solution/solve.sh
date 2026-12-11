#!/bin/bash
# Reference solution: the upstream change set v1.0.0..v2.0.0 of craigmccaskill/posthorn under core/
# (source files and go.mod/go.sum; tests and the providertest tooling are left out).
set -euo pipefail
cd "${REPO:-/workspace/repo}"
git apply --whitespace=nowarn <<'UPSTREAM_PATCH'
diff --git a/core/Dockerfile b/core/Dockerfile
index c5b79b6..783abd8 100644
--- a/core/Dockerfile
+++ b/core/Dockerfile
@@ -7,7 +7,11 @@
 #           posthorn:local
 
 # --- Stage 1: build the static binary ----------------------------------
-FROM golang:1.25-alpine AS builder
+# Base images pinned by manifest-list digest (#39) so a tag repoint
+# upstream can't silently change what we build from. Dependabot keeps
+# the digests fresh (.github/dependabot.yml); the tag comment is for
+# humans.
+FROM golang:1.26.8-alpine@sha256:8ac98ca534ac3f51e1f420a1dd2c15e74c75cfa0f23f3ad27eb5d7236c349a0c AS builder
 
 ARG VERSION=dev
 ARG TARGETOS=linux
@@ -39,7 +43,7 @@ RUN --mount=type=cache,target=/go/pkg/mod \
         ./cmd/posthorn
 
 # --- Stage 2: minimal runtime ------------------------------------------
-FROM gcr.io/distroless/static:nonroot
+FROM gcr.io/distroless/static:nonroot@sha256:e2e927ec666bae08560abb3c55d0659eceabb657f56b6782ab500a9fc7f555e3
 
 LABEL org.opencontainers.image.title="Posthorn" \
       org.opencontainers.image.description="The unified outbound mail layer for self-hosted projects" \
diff --git a/core/captcha/captcha.go b/core/captcha/captcha.go
new file mode 100644
index 0000000..b88d5c8
--- /dev/null
+++ b/core/captcha/captcha.go
@@ -0,0 +1,100 @@
+// Package captcha verifies a Cloudflare Turnstile response token — the
+// escalation tier of the spam ladder (#33). Reputation (#44) and
+// proof-of-browser (#45) stop bots that reuse identities or don't run
+// JavaScript; Turnstile is the backstop for the ones that do render the
+// page and execute a real browser. It's opt-in per endpoint because it
+// adds a third-party dependency and a visible widget.
+package captcha
+
+import (
+	"context"
+	"encoding/json"
+	"errors"
+	"fmt"
+	"net/http"
+	"net/url"
+	"strings"
+	"time"
+)
+
+// defaultBaseURL is Cloudflare Turnstile's siteverify endpoint.
+const defaultBaseURL = "https://challenges.cloudflare.com/turnstile/v0/siteverify"
+
+// ErrFailed means the provider verified the token and rejected it (a
+// bad, missing, or already-used response). Distinct from a transport or
+// provider error, which the caller handles per its fail-open policy.
+var ErrFailed = errors.New("captcha: token rejected by provider")
+
+// Config configures a Verifier.
+type Config struct {
+	BaseURL string // "" → Cloudflare's public siteverify
+	Secret  string // Turnstile secret key
+	Timeout time.Duration
+}
+
+// Verifier verifies Turnstile tokens against the provider.
+type Verifier struct {
+	baseURL string
+	secret  string
+	http    *http.Client
+}
+
+// New builds a Verifier.
+func New(cfg Config) (*Verifier, error) {
+	if cfg.Secret == "" {
+		return nil, errors.New("captcha: secret is required")
+	}
+	base := cfg.BaseURL
+	if base == "" {
+		base = defaultBaseURL
+	}
+	timeout := cfg.Timeout
+	if timeout <= 0 {
+		timeout = 3 * time.Second
+	}
+	return &Verifier{baseURL: base, secret: cfg.Secret, http: &http.Client{Timeout: timeout}}, nil
+}
+
+type siteverifyResponse struct {
+	Success bool `json:"success"`
+}
+
+// Verify submits the response token to the provider. Returns nil when
+// the provider accepts it, ErrFailed when the provider rejects it, or a
+// wrapped transport/provider error otherwise (the caller decides whether
+// to fail open or closed).
+func (v *Verifier) Verify(ctx context.Context, token, remoteIP string) error {
+	if strings.TrimSpace(token) == "" {
+		// No token at all is a definite failure, not a provider error —
+		// no point spending a network round-trip on it.
+		return ErrFailed
+	}
+	form := url.Values{"secret": {v.secret}, "response": {token}}
+	if remoteIP != "" {
+		form.Set("remoteip", remoteIP)
+	}
+
+	req, err := http.NewRequestWithContext(ctx, http.MethodPost, v.baseURL, strings.NewReader(form.Encode()))
+	if err != nil {
+		return fmt.Errorf("captcha: build request: %w", err)
+	}
+	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
+
+	resp, err := v.http.Do(req)
+	if err != nil {
+		return fmt.Errorf("captcha: provider request: %w", err)
+	}
+	defer func() { _ = resp.Body.Close() }()
+	if resp.StatusCode != http.StatusOK {
+		return fmt.Errorf("captcha: provider status %d", resp.StatusCode)
+	}
+
+	var sv siteverifyResponse
+	if err := json.NewDecoder(resp.Body).Decode(&sv); err != nil {
+		return fmt.Errorf("captcha: decode response: %w", err)
+	}
+	if !sv.Success {
+		return ErrFailed
+	}
+	return nil
+}
diff --git a/core/cmd/posthorn/main.go b/core/cmd/posthorn/main.go
index bd4961e..eb2fa1a 100644
--- a/core/cmd/posthorn/main.go
+++ b/core/cmd/posthorn/main.go
@@ -29,9 +29,11 @@ import (
 	"github.com/craigmccaskill/posthorn/config"
 	"github.com/craigmccaskill/posthorn/gateway"
 	"github.com/craigmccaskill/posthorn/ingress"
+	"github.com/craigmccaskill/posthorn/lifecycle"
 	"github.com/craigmccaskill/posthorn/metrics"
 	"github.com/craigmccaskill/posthorn/smtp"
 	"github.com/craigmccaskill/posthorn/spam"
+	"github.com/craigmccaskill/posthorn/storage"
 	"github.com/craigmccaskill/posthorn/transport"
 )
 
@@ -42,8 +44,9 @@ var version = "v0.0.1-dev"
 const usage = `posthorn — the unified outbound mail layer for self-hosted projects.
 
 Usage:
-  posthorn serve     [--config <path>] [--listen <addr>]
-  posthorn validate  [--config <path>]
+  posthorn serve         [--config <path>] [--listen <addr>]
+  posthorn validate      [--config <path>]
+  posthorn suppressions  <list | add <email> [--reason <r>] | remove <email>> [--config <path>]
   posthorn version
   posthorn help
 
@@ -53,6 +56,9 @@ Default listen addr:  :8080
 Examples:
   posthorn serve --config ./posthorn.toml --listen :8080
   posthorn validate --config ./posthorn.toml
+  posthorn suppressions list --config ./posthorn.toml
+  posthorn suppressions add bounced@example.com --config ./posthorn.toml
+  posthorn suppressions remove bounced@example.com --config ./posthorn.toml
 `
 
 func main() {
@@ -75,6 +81,11 @@ func main() {
 			fmt.Fprintln(os.Stderr, "posthorn:", err)
 			os.Exit(1)
 		}
+	case "suppressions":
+		if err := runSuppressions(args); err != nil {
+			fmt.Fprintln(os.Stderr, "posthorn:", err)
+			os.Exit(1)
+		}
 	case "version", "-v", "--version":
 		fmt.Println("posthorn", version)
 	case "help", "-h", "--help":
@@ -108,16 +119,63 @@ func runServe(args []string) error {
 		slog.Int("endpoints", len(cfg.Endpoints)),
 	)
 
-	mux, err := buildMux(cfg, logger)
+	// One metrics registry + recorder for the whole process, shared by the
+	// HTTP mux (which also exposes /metrics) and the SMTP ingress (#57) so
+	// SMTP submissions land in the same scrape as HTTP ones.
+	metricsReg := metrics.New()
+	recorder := metrics.NewRecorder(metricsReg)
+
+	// v2.0: optional storage spine (FR76). Presence-activates (NFR25);
+	// without [storage] the gate stays nil and every path is v1.x.
+	var gate *storage.Gate
+	if cfg.Storage != nil {
+		maxSize, err := spam.ParseSize(cfg.Storage.EffectiveMaxSize())
+		if err != nil {
+			return fmt.Errorf("storage.max_size: %w", err)
+		}
+		store, err := storage.Open(storage.Config{
+			Path:      cfg.Storage.Path,
+			InMemory:  cfg.Storage.InMemory,
+			Retention: cfg.Storage.EffectiveRetention(),
+			MaxSize:   maxSize,
+		})
+		if err != nil {
+			return fmt.Errorf("open storage: %w", err)
+		}
+		defer func() { _ = store.Close() }()
+		gate = storage.NewGate(store, logger)
+		recorder.SetStorageHealthy(true)
+		logger.Info("storage_enabled",
+			slog.String("path", cfg.Storage.Path),
+			slog.Bool("in_memory", cfg.Storage.InMemory),
+			slog.Duration("retention", cfg.Storage.EffectiveRetention()),
+			slog.String("max_size", cfg.Storage.EffectiveMaxSize()),
+		)
+	}
+
+	mux, transports, err := buildMux(cfg, logger, metricsReg, recorder, gate)
 	if err != nil {
 		return fmt.Errorf("build router: %w", err)
 	}
 
+	// Server-level timeouts bound slow-body senders and slow-reading
+	// clients so they can't hold a connection indefinitely (#42).
+	// WriteTimeout's deadline is set when the request headers are read,
+	// so it must cover the WHOLE remaining request: body read (bounded
+	// by ReadTimeout) plus handler execution (bounded by the handler's
+	// own 10s requestTimeout, which includes retry backoff). It must
+	// therefore exceed ReadTimeout + requestTimeout, or a legitimate
+	// slow upload followed by a provider retry would have its response
+	// truncated after the mail was already sent — and form mode has no
+	// idempotency, so the user's resubmit would double-send.
 	server := &http.Server{
 		Addr:              *listen,
 		Handler:           mux,
 		ReadHeaderTimeout: 5 * time.Second,
+		ReadTimeout:       15 * time.Second,
+		WriteTimeout:      30 * time.Second, // > ReadTimeout (15s) + handler requestTimeout (10s)
 		IdleTimeout:       60 * time.Second,
+		MaxHeaderBytes:    64 << 10, // 64 KB; explicit, was stdlib 1MB default
 	}
 
 	// HTTP ingress is the v1.0 form/api-mode listener. v1.0 block D
@@ -130,11 +188,17 @@ func runServe(args []string) error {
 	// v1.0 block D: optional SMTP listener (FR62). Built only when the
 	// operator's TOML includes [smtp_listener].
 	if cfg.SMTPListener != nil {
-		smtpIng, err := buildSMTPIngress(cfg.SMTPListener, logger)
+		smtpIng, smtpTransport, err := buildSMTPIngress(cfg.SMTPListener, logger, recorder)
 		if err != nil {
 			return fmt.Errorf("build smtp_listener: %w", err)
 		}
+		if gate != nil {
+			if l, ok := smtpIng.(*smtp.Listener); ok {
+				l.AttachStorage(gate)
+			}
+		}
 		ingresses = append(ingresses, smtpIng)
+		transports[smtpListenerEndpoint] = smtpTransport
 		logger.Info("smtp_listener registered",
 			slog.String("listen", cfg.SMTPListener.Listen),
 			slog.String("transport", cfg.SMTPListener.Transport.Type),
@@ -142,17 +206,85 @@ func runServe(args []string) error {
 		)
 	}
 
+	// v2.0: background retry worker + storage maintenance (FR78-FR80).
+	// Both stop when the ingresses shut down.
+	if gate != nil {
+		ctx, stop := context.WithCancel(context.Background())
+		defer stop()
+		worker := &storage.Worker{
+			Store:  gate.Store(),
+			Send:   queuedSendFunc(transports),
+			Logger: logger,
+		}
+		go worker.Run(ctx, storage.Hooks{
+			OnSent:       recorder.QueueSent,
+			OnRetryAgain: recorder.QueueRetried,
+			OnDeadLetter: recorder.QueueDeadLettered,
+		})
+		go gate.RunMaintenance(ctx, 0, 0, cfg.Storage.EffectiveRetention(), storage.MaintenanceHooks{
+			OnHealth: recorder.SetStorageHealthy,
+			OnDepth:  recorder.SetQueueDepth,
+		})
+
+		// v2.0: lifecycle event ingestion + callback forwarding (FR82-FR85).
+		if cfg.Lifecycle != nil {
+			webhooks := map[string]lifecycle.Webhook{}
+			for _, ep := range cfg.Endpoints {
+				if ep.WebhookURL != "" {
+					webhooks[ep.Path] = lifecycle.Webhook{URL: ep.WebhookURL, Secret: ep.WebhookSecret}
+				}
+			}
+			fwd := &lifecycle.Forwarder{
+				Webhooks: webhooks,
+				Gate:     gate,
+				Logger:   logger,
+				OnResult: recorder.LifecycleForward,
+			}
+			eventsHandler, err := lifecycle.NewHandler(
+				cfg.Lifecycle.BasicAuthUsername, cfg.Lifecycle.BasicAuthPassword,
+				gate, fwd, logger, recorder)
+			if err != nil {
+				return fmt.Errorf("build lifecycle handler: %w", err)
+			}
+			mux.Handle("/events/postmark", eventsHandler)
+			go fwd.RunQueue(ctx, 0)
+			logger.Info("lifecycle_enabled", slog.Int("webhook_endpoints", len(webhooks)))
+		}
+	}
+
 	return runIngressesUntilSignal(ingresses, logger)
 }
 
+// smtpListenerEndpoint is the submission-log endpoint label for mail
+// accepted by the SMTP listener (it has no HTTP path).
+const smtpListenerEndpoint = "smtp_listener"
+
+// queuedSendFunc resolves a queued submission's endpoint back to its
+// transport. An endpoint that no longer exists in the config (edited
+// between restarts) yields a terminal error, which dead-letters the
+// row rather than looping forever.
+func queuedSendFunc(transports map[string]transport.Transport) storage.SendFunc {
+	return func(ctx context.Context, endpoint string, msg transport.Message) (transport.SendResult, error) {
+		t, ok := transports[endpoint]
+		if !ok {
+			return transport.SendResult{}, &transport.TransportError{
+				Class:   transport.ErrTerminal,
+				Message: fmt.Sprintf("endpoint %q no longer configured", endpoint),
+			}
+		}
+		return t.Send(ctx, msg)
+	}
+}
+
 // buildSMTPIngress converts the config-package SMTPListenerConfig into
 // the smtp-package ListenerConfig, constructs the outbound transport
 // via the same registry the HTTP endpoints use, and returns the
-// resulting smtp.Listener (which satisfies ingress.Ingress).
-func buildSMTPIngress(c *config.SMTPListenerConfig, logger *slog.Logger) (ingress.Ingress, error) {
+// resulting smtp.Listener (which satisfies ingress.Ingress) plus the
+// transport itself (the retry worker needs it to replay queued rows).
+func buildSMTPIngress(c *config.SMTPListenerConfig, logger *slog.Logger, recorder *metrics.Recorder) (ingress.Ingress, transport.Transport, error) {
 	tp, err := buildTransport(c.Transport)
 	if err != nil {
-		return nil, fmt.Errorf("transport: %w", err)
+		return nil, nil, fmt.Errorf("transport: %w", err)
 	}
 	// Parse max_message_size (default 1MB if unset).
 	rawSize := c.MaxMessageSize
@@ -161,7 +293,7 @@ func buildSMTPIngress(c *config.SMTPListenerConfig, logger *slog.Logger) (ingres
 	}
 	maxBody, err := spam.ParseSize(rawSize)
 	if err != nil {
-		return nil, fmt.Errorf("max_message_size: %w", err)
+		return nil, nil, fmt.Errorf("max_message_size: %w", err)
 	}
 	listenerCfg := smtp.ListenerConfig{
 		Listen:                  c.Listen,
@@ -173,6 +305,8 @@ func buildSMTPIngress(c *config.SMTPListenerConfig, logger *slog.Logger) (ingres
 		AllowedSenders:          c.AllowedSenders,
 		AllowedRecipients:       c.AllowedRecipients,
 		MaxRecipientsPerSession: c.MaxRecipientsPerSession,
+		MaxConnections:          c.MaxConnections,
+		MaxConnectionsPerIP:     c.MaxConnectionsPerIP,
 		MaxMessageSize:          rawSize,
 		IdleTimeout:             c.IdleTimeout,
 		Transport:               c.Transport,
@@ -182,9 +316,13 @@ func buildSMTPIngress(c *config.SMTPListenerConfig, logger *slog.Logger) (ingres
 		listenerCfg.SMTPUsers[i] = smtp.User{Username: u.Username, Password: u.Password}
 	}
 	if err := listenerCfg.Validate(); err != nil {
-		return nil, err
+		return nil, nil, err
 	}
-	return smtp.New(listenerCfg, tp, maxBody, logger, nil /* recorder wired by buildMux for HTTP only in v1.0 */)
+	ing, err := smtp.New(listenerCfg, tp, maxBody, logger, recorder)
+	if err != nil {
+		return nil, nil, err
+	}
+	return ing, tp, nil
 }
 
 // runIngressesUntilSignal starts each ingress in its own goroutine,
@@ -269,7 +407,21 @@ func runValidate(args []string) error {
 		}
 	}
 
-	fmt.Printf("config OK: %d endpoint(s)\n", len(cfg.Endpoints))
+	// Build the SMTP ingress too (#58): its semantic checks (smtp_users
+	// required, TLS cert/key readable, client-cert CA parseable) live in
+	// buildSMTPIngress, not config.Load — so without this a listener-only
+	// config that passes `validate` could still fail at `serve`.
+	if cfg.SMTPListener != nil {
+		if _, _, err := buildSMTPIngress(cfg.SMTPListener, buildLogger(cfg.Logging), nil); err != nil {
+			return fmt.Errorf("smtp_listener: %w", err)
+		}
+	}
+
+	summary := fmt.Sprintf("%d endpoint(s)", len(cfg.Endpoints))
+	if cfg.SMTPListener != nil {
+		summary += " + smtp_listener"
+	}
+	fmt.Printf("config OK: %s\n", summary)
 	return nil
 }
 
@@ -283,24 +435,26 @@ func runValidate(args []string) error {
 // The mux additionally registers `/healthz` (FR54) and `/metrics`
 // (FR55) at fixed paths. Operators can firewall those paths at the
 // reverse proxy if internal-only access is desired.
-func buildMux(cfg *config.Config, logger *slog.Logger) (*http.ServeMux, error) {
+func buildMux(cfg *config.Config, logger *slog.Logger, metricsReg *metrics.Registry, recorder *metrics.Recorder, gate *storage.Gate) (*http.ServeMux, map[string]transport.Transport, error) {
 	mux := http.NewServeMux()
-
-	metricsReg := metrics.New()
-	recorder := metrics.NewRecorder(metricsReg)
+	transports := make(map[string]transport.Transport, len(cfg.Endpoints))
 
 	for i, ep := range cfg.Endpoints {
 		t, err := buildTransport(ep.Transport)
 		if err != nil {
-			return nil, fmt.Errorf("endpoints[%d] (%s): transport: %w", i, ep.Path, err)
+			return nil, nil, fmt.Errorf("endpoints[%d] (%s): transport: %w", i, ep.Path, err)
 		}
 		h, err := gateway.New(ep, t,
 			gateway.WithLogger(logger),
 			gateway.WithRecorder(recorder),
 		)
 		if err != nil {
-			return nil, fmt.Errorf("endpoints[%d] (%s): %w", i, ep.Path, err)
+			return nil, nil, fmt.Errorf("endpoints[%d] (%s): %w", i, ep.Path, err)
 		}
+		if gate != nil {
+			h.AttachStorage(gate)
+		}
+		transports[ep.Path] = t
 		mux.Handle(ep.Path, h)
 		logger.Info("endpoint registered",
 			slog.String("path", ep.Path),
@@ -309,13 +463,19 @@ func buildMux(cfg *config.Config, logger *slog.Logger) (*http.ServeMux, error) {
 		)
 	}
 
-	// FR54: /healthz — always-on liveness probe.
-	mux.Handle("/healthz", metrics.HealthzHandler())
+	// FR54: /healthz — always-on liveness probe. With storage configured
+	// it also reports the canary state (FR80); always 200 because a
+	// degraded disk doesn't stop mail flow (NFR27).
+	var storageState metrics.StorageState
+	if gate != nil {
+		storageState = gate.Healthy
+	}
+	mux.Handle("/healthz", metrics.HealthzHandlerWithStorage(storageState))
 	// FR55: /metrics — Prometheus exposition. Same registry as the
 	// Recorder above so all observations land in the scrape.
 	mux.Handle("/metrics", metricsReg.Handler())
 
-	return mux, nil
+	return mux, transports, nil
 }
 
 // buildTransport constructs a transport from its config block. Dispatch
diff --git a/core/cmd/posthorn/suppressions.go b/core/cmd/posthorn/suppressions.go
new file mode 100644
index 0000000..0382af8
--- /dev/null
+++ b/core/cmd/posthorn/suppressions.go
@@ -0,0 +1,121 @@
+package main
+
+import (
+	"flag"
+	"fmt"
+	"os"
+	"text/tabwriter"
+	"time"
+
+	"github.com/craigmccaskill/posthorn/config"
+	"github.com/craigmccaskill/posthorn/spam"
+	"github.com/craigmccaskill/posthorn/storage"
+)
+
+// runSuppressions implements `posthorn suppressions` (FR87, ADR-23) —
+// the management and GDPR-erasure surface for the suppression list.
+// Operates directly on the configured storage file; there is no HTTP
+// admin API by design. Run it against a live instance's file freely:
+// SQLite WAL handles a concurrent reader/writer from the same host.
+func runSuppressions(args []string) error {
+	if len(args) < 1 {
+		return fmt.Errorf("suppressions: subcommand required: list | add <email> | remove <email>")
+	}
+	sub := args[0]
+	rest := args[1:]
+
+	// add/remove take the email as the first positional after the verb.
+	var email string
+	if sub == "add" || sub == "remove" {
+		if len(rest) < 1 || len(rest[0]) == 0 || rest[0][0] == '-' {
+			return fmt.Errorf("suppressions %s: email argument required", sub)
+		}
+		email = rest[0]
+		rest = rest[1:]
+	}
+
+	fs := flag.NewFlagSet("suppressions "+sub, flag.ContinueOnError)
+	configPath := fs.String("config", "/etc/posthorn/config.toml", "path to TOML config file")
+	reason := fs.String("reason", storage.ReasonManual, "suppression reason (add only)")
+	if err := fs.Parse(rest); err != nil {
+		return err
+	}
+
+	st, err := openConfiguredStore(*configPath)
+	if err != nil {
+		return err
+	}
+	defer func() { _ = st.Close() }()
+
+	switch sub {
+	case "list":
+		rows, err := st.ListSuppressions(10000)
+		if err != nil {
+			return err
+		}
+		if len(rows) == 0 {
+			fmt.Println("no suppressions")
+			return nil
+		}
+		w := tabwriter.NewWriter(os.Stdout, 0, 4, 2, ' ', 0)
+		_, _ = fmt.Fprintln(w, "EMAIL\tREASON\tSOURCE\tSINCE")
+		for _, r := range rows {
+			src := r.SourceEndpoint
+			if src == "" {
+				src = "-"
+			}
+			_, _ = fmt.Fprintf(w, "%s\t%s\t%s\t%s\n", r.Email, r.Reason, src, r.CreatedAt.Format(time.RFC3339))
+		}
+		return w.Flush()
+
+	case "add":
+		if err := st.AddSuppression(email, *reason, "", time.Now()); err != nil {
+			return err
+		}
+		fmt.Printf("suppressed %s (%s)\n", email, *reason)
+		return nil
+
+	case "remove":
+		n, err := st.RemoveSuppression(email)
+		if err != nil {
+			return err
+		}
+		if n == 0 {
+			fmt.Printf("%s was not suppressed\n", email)
+		} else {
+			fmt.Printf("removed %s (%d entr%s)\n", email, n, plural(n, "y", "ies"))
+		}
+		return nil
+
+	default:
+		return fmt.Errorf("suppressions: unknown subcommand %q (want list | add | remove)", sub)
+	}
+}
+
+// openConfiguredStore loads the config and opens its storage file.
+func openConfiguredStore(configPath string) (*storage.Store, error) {
+	cfg, err := config.Load(configPath)
+	if err != nil {
+		return nil, err
+	}
+	if cfg.Storage == nil {
+		return nil, fmt.Errorf("no [storage] block in %s — suppressions need the storage layer", configPath)
+	}
+	maxSize, err := spam.ParseSize(cfg.Storage.EffectiveMaxSize())
+	if err != nil {
+		return nil, fmt.Errorf("storage.max_size: %w", err)
+	}
+	return storage.Open(storage.Config{
+		Path:      cfg.Storage.Path,
+		InMemory:  cfg.Storage.InMemory,
+		Retention: cfg.Storage.EffectiveRetention(),
+		MaxSize:   maxSize,
+	})
+}
+
+func plural(n int64, one, many string) string {
+	if n == 1 {
+		return one
+	}
+	return many
+}
diff --git a/core/config/config.go b/core/config/config.go
index 641bca1..f9e8efc 100644
--- a/core/config/config.go
+++ b/core/config/config.go
@@ -9,7 +9,10 @@ package config
 import (
 	"errors"
 	"fmt"
+	"net"
 	"net/mail"
+	"net/netip"
+	"net/url"
 	"os"
 	"regexp"
 	"strings"
@@ -25,6 +28,88 @@ type Config struct {
 	Endpoints    []EndpointConfig    `toml:"endpoints"`
 	Logging      LoggingConfig       `toml:"logging"`
 	SMTPListener *SMTPListenerConfig `toml:"smtp_listener"`
+	Storage      *StorageConfig      `toml:"storage"`
+	Lifecycle    *LifecycleConfig    `toml:"lifecycle"`
+}
+
+// LifecycleConfig is the optional top-level [lifecycle] block (FR82,
+// ADR-22). Presence enables the Postmark event-ingestion endpoint
+// (`/events/postmark`) on the main HTTP listener. Requires [storage]
+// (event correlation reads the submission log) — enforced in
+// Config.Validate. Basic auth is mandatory and fail-closed: Posthorn's
+// first inbound-from-a-third-party surface never runs open (NFR25).
+type LifecycleConfig struct {
+	// BasicAuthUsername/BasicAuthPassword protect the event endpoint.
+	// Postmark supports setting both on the webhook URL natively. The
+	// password falls under NFR3/NFR29: never logged.
+	BasicAuthUsername string `toml:"basic_auth_username"`
+	BasicAuthPassword string `toml:"basic_auth_password"`
+}
+
+// Validate runs structural checks on the lifecycle block.
+func (l *LifecycleConfig) Validate() error {
+	if l.BasicAuthUsername == "" || l.BasicAuthPassword == "" {
+		return errors.New("basic_auth_username and basic_auth_password are required (the event endpoint never runs unauthenticated)")
+	}
+	return nil
+}
+
+// StorageConfig is the optional top-level [storage] block (FR76,
+// ADR-20/21). Nil after parse means every storage-dependent v2.0
+// behavior is disabled and the pipeline is byte-identical to v1.x
+// (NFR25: presence-activates, never default-on).
+type StorageConfig struct {
+	// Path is the SQLite file location. Required unless InMemory.
+	Path string `toml:"path"`
+
+	// InMemory runs a private in-memory database — tests and dry
+	// evaluation only; nothing survives a restart.
+	InMemory bool `toml:"in_memory"`
+
+	// Retention bounds how long completed submission rows live (FR79).
+	// Default 30d. Suppressions are exempt by design (ADR-23).
+	Retention Duration `toml:"retention"`
+
+	// MaxSize caps the database file size (FR79) so Posthorn can never
+	// fill the disk on its own. Parsed like max_body_size ("1GB",
+	// "256MB"). Default 1GB.
+	MaxSize string `toml:"max_size"`
+}
+
+// Storage defaults applied by EffectiveRetention/EffectiveMaxSize.
+const (
+	DefaultStorageRetention = 30 * 24 * time.Hour
+	DefaultStorageMaxSize   = "1GB"
+)
+
+// EffectiveRetention returns the configured retention or the 30d default.
+func (s *StorageConfig) EffectiveRetention() time.Duration {
+	if s == nil || s.Retention.Std() <= 0 {
+		return DefaultStorageRetention
+	}
+	return s.Retention.Std()
+}
+
+// EffectiveMaxSize returns the configured cap string or the 1GB default.
+func (s *StorageConfig) EffectiveMaxSize() string {
+	if s == nil || s.MaxSize == "" {
+		return DefaultStorageMaxSize
+	}
+	return s.MaxSize
+}
+
+// Validate runs structural checks on the storage block.
+func (s *StorageConfig) Validate() error {
+	if s.Path == "" && !s.InMemory {
+		return errors.New("path is required (or set in_memory = true for tests)")
+	}
+	if s.Path != "" && s.InMemory {
+		return errors.New("path and in_memory are mutually exclusive")
+	}
+	if s.Retention.Std() < 0 {
+		return errors.New("retention must be positive")
+	}
+	return nil
 }
 
 // SMTPListenerConfig is the top-level [smtp_listener] block (FR62).
@@ -42,17 +127,31 @@ type SMTPListenerConfig struct {
 	// plaintext, only sensible for local development).
 	RequireTLS *bool `toml:"require_tls"`
 
-	TLSCert                 string              `toml:"tls_cert"`
-	TLSKey                  string              `toml:"tls_key"`
-	ClientCertCA            string              `toml:"client_cert_ca"`
-	AuthRequired            string              `toml:"auth_required"`
-	SMTPUsers               []SMTPUser          `toml:"smtp_users"`
-	AllowedSenders          []string            `toml:"allowed_senders"`
-	AllowedRecipients       []string            `toml:"allowed_recipients"`
-	MaxRecipientsPerSession int                 `toml:"max_recipients_per_session"`
-	MaxMessageSize          string              `toml:"max_message_size"`
-	IdleTimeout             Duration            `toml:"idle_timeout"`
-	Transport               TransportConfig     `toml:"transport"`
+	TLSCert                 string          `toml:"tls_cert"`
+	TLSKey                  string          `toml:"tls_key"`
+	ClientCertCA            string          `toml:"client_cert_ca"`
+	AuthRequired            string          `toml:"auth_required"`
+	SMTPUsers               []SMTPUser      `toml:"smtp_users"`
+	AllowedSenders          []string        `toml:"allowed_senders"`
+	AllowedRecipients       []string        `toml:"allowed_recipients"`
+	MaxRecipientsPerSession int             `toml:"max_recipients_per_session"`
+	MaxMessageSize          string          `toml:"max_message_size"`
+	IdleTimeout             Duration        `toml:"idle_timeout"`
+	Transport               TransportConfig `toml:"transport"`
+
+	// TrustedNetwork acknowledges that an auth_required = "none"
+	// listener bound to a non-loopback/non-private address is reachable
+	// only from a trusted network (Docker bridge with no port exposure,
+	// VPN, firewall). Without it, that combination is a parse error —
+	// an unauthenticated listener on a public bind is an open relay
+	// gated only by the sender allowlist (#41).
+	TrustedNetwork bool `toml:"trusted_network"`
+
+	// MaxConnections caps concurrent SMTP connections across all
+	// clients; MaxConnectionsPerIP caps them per remote IP (#50).
+	// 0 = defaults (100 / 16). Excess connections get 421 and close.
+	MaxConnections      int `toml:"max_connections"`
+	MaxConnectionsPerIP int `toml:"max_connections_per_ip"`
 }
 
 // SMTPUser is a single AUTH PLAIN credential pair.
@@ -68,6 +167,13 @@ const (
 	AuthAPIKey = "api-key"
 )
 
+// Body format values for EndpointConfig.BodyFormat. Empty / unset is
+// equivalent to BodyFormatText (FR71 — v1.x configs unchanged).
+const (
+	BodyFormatText = "text"
+	BodyFormatHTML = "html"
+)
+
 // EndpointConfig configures one ingress endpoint. Multiple endpoints in one
 // Config are independent — no shared rate-limit budget, no cross-endpoint
 // state (FR2).
@@ -78,23 +184,34 @@ const (
 //   - API-key mode (v1.1): server-to-server callers POST JSON bodies with
 //     Authorization: Bearer <key>; browser defenses do not apply (FR31, FR32).
 type EndpointConfig struct {
-	Path                 string           `toml:"path"`
-	To                   []string         `toml:"to"`
-	From                 string           `toml:"from"`
-	Transport            TransportConfig  `toml:"transport"`
-	RateLimit            *RateLimitConfig `toml:"rate_limit"`
-	TrustedProxies       []string         `toml:"trusted_proxies"`
-	Honeypot             string           `toml:"honeypot"`
-	AllowedOrigins       []string         `toml:"allowed_origins"`
-	MaxBodySize          string           `toml:"max_body_size"` // e.g. "32KB"; parsed at handler-construction time
-	Required             []string         `toml:"required"`
-	EmailField           string           `toml:"email_field"`
-	ReplyToEmailField    string           `toml:"reply_to_email_field"`
-	Subject              string           `toml:"subject"`
-	Body                 string           `toml:"body"`
-	LogFailedSubmissions *bool            `toml:"log_failed_submissions"`
-	RedirectSuccess      string           `toml:"redirect_success"`
-	RedirectError        string           `toml:"redirect_error"`
+	Path              string           `toml:"path"`
+	To                []string         `toml:"to"`
+	From              string           `toml:"from"`
+	Transport         TransportConfig  `toml:"transport"`
+	RateLimit         *RateLimitConfig `toml:"rate_limit"`
+	TrustedProxies    []string         `toml:"trusted_proxies"`
+	Honeypot          string           `toml:"honeypot"`
+	AllowedOrigins    []string         `toml:"allowed_origins"`
+	MaxBodySize       string           `toml:"max_body_size"` // e.g. "32KB"; parsed at handler-construction time
+	Required          []string         `toml:"required"`
+	EmailField        string           `toml:"email_field"`
+	ReplyToEmailField string           `toml:"reply_to_email_field"`
+	Subject           string           `toml:"subject"`
+	Body              string           `toml:"body"`
+
+	// v2.0 block E: HTML body (FR71, FR72, ADR-19). BodyFormat selects
+	// how Body renders: "text" (default; v1.x behavior) or "html", which
+	// renders through html/template with contextual auto-escaping —
+	// submitter values are inert markup by construction. TextBody is an
+	// optional explicit plain-text template for the multipart fallback
+	// part; when unset, the text part is auto-derived from the rendered
+	// HTML. TextBody without BodyFormat = "html" is a parse error.
+	BodyFormat string `toml:"body_format"`
+	TextBody   string `toml:"text_body"`
+
+	LogFailedSubmissions *bool  `toml:"log_failed_submissions"`
+	RedirectSuccess      string `toml:"redirect_success"`
+	RedirectError        string `toml:"redirect_error"`
 
 	// v1.1: API mode. Auth selects the endpoint shape; empty defaults to
 	// AuthForm preserving v1.0 behavior (FR31, FR45). APIKeys is the list
@@ -126,6 +243,248 @@ type EndpointConfig struct {
 	// csrf_secret at parse time.
 	CSRFSecret   string   `toml:"csrf_secret"`
 	CSRFTokenTTL Duration `toml:"csrf_token_ttl"`
+
+	// Reputation: optional StopForumSpam lookup on the submitter email/IP
+	// (form-mode only). Content-agnostic — targets repeat form-spam
+	// identities. See ReputationConfig.
+	Reputation *ReputationConfig `toml:"reputation"`
+
+	// ProofOfBrowser: optional JS-gated submit token (form-mode only,
+	// #45/ADR-18). Blocks bots that POST directly without executing the
+	// page JavaScript that fetches the token. See ProofOfBrowserConfig.
+	ProofOfBrowser *ProofOfBrowserConfig `toml:"proof_of_browser"`
+
+	// Captcha: optional Cloudflare Turnstile verification (form-mode only,
+	// #33). The escalation tier — stops bots that render JS. See
+	// CaptchaConfig.
+	Captcha *CaptchaConfig `toml:"captcha"`
+
+	// v2.0 block E: file attachments (FR90, ADR-25). Opt-in: without
+	// this block, form-mode file parts are dropped exactly as v1.x and
+	// api-mode attachments are rejected. See AttachmentsConfig.
+	Attachments *AttachmentsConfig `toml:"attachments"`
+
+	// v2.0 block E: lifecycle callbacks (FR84). When WebhookURL is set,
+	// normalized delivery/bounce/complaint events for mail sent through
+	// this endpoint are POSTed there, signed with HMAC-SHA256 of the
+	// body under WebhookSecret (X-Posthorn-Signature: sha256=<hex>).
+	// Requires the top-level [lifecycle] block — a webhook_url with no
+	// event ingestion would never fire, which is exactly the
+	// looks-configured-but-isn't footgun ADR-10 exists to prevent.
+	// WebhookSecret falls under NFR3/NFR29: never logged.
+	WebhookURL    string `toml:"webhook_url"`
+	WebhookSecret string `toml:"webhook_secret"`
+}
+
+// AttachmentsConfig configures opt-in file attachments
+// (`[endpoints.attachments]`, FR90/FR91, ADR-25). AllowedTypes is
+// deliberately required with no default: any default list is a silent
+// security decision made on the operator's behalf. Enforcement runs
+// against the sniffed content type of the actual bytes — the
+// client-declared type is attacker-controlled and ignored for
+// authorization.
+type AttachmentsConfig struct {
+	// AllowedTypes is the accepted content-type allowlist. Exact
+	// ("application/pdf") or family wildcard ("image/*"). Matched
+	// against the sniffed type, so only sniffable types are usable —
+	// text-family formats (CSV etc.) sniff as text/plain.
+	AllowedTypes []string `toml:"allowed_types"`
+
+	// MaxCount bounds files per submission. Default 5.
+	MaxCount int `toml:"max_count"`
+
+	// MaxTotalSize bounds the combined decoded size ("10MB" default).
+	MaxTotalSize string `toml:"max_total_size"`
+}
+
+// Attachment defaults.
+const (
+	DefaultAttachmentMaxCount  = 5
+	DefaultAttachmentTotalSize = "10MB"
+)
+
+// EffectiveMaxCount returns MaxCount or the default.
+func (a *AttachmentsConfig) EffectiveMaxCount() int {
+	if a == nil || a.MaxCount <= 0 {
+		return DefaultAttachmentMaxCount
+	}
+	return a.MaxCount
+}
+
+// EffectiveMaxTotalSize returns MaxTotalSize or the default.
+func (a *AttachmentsConfig) EffectiveMaxTotalSize() string {
+	if a == nil || a.MaxTotalSize == "" {
+		return DefaultAttachmentTotalSize
+	}
+	return a.MaxTotalSize
+}
+
+// Validate runs structural checks on the attachments block (ADR-25
+// fail-closed rules).
+func (a *AttachmentsConfig) Validate() error {
+	if len(a.AllowedTypes) == 0 {
+		return errors.New("allowed_types: required — attachments are fail-closed, name the types you accept (e.g. [\"application/pdf\", \"image/*\"])")
+	}
+	for i, t := range a.AllowedTypes {
+		parts := strings.Split(t, "/")
+		if len(parts) != 2 || parts[0] == "" || parts[1] == "" || t != strings.ToLower(t) {
+			return fmt.Errorf("allowed_types[%d]: %q is not a lowercase type/subtype or type/* pattern", i, t)
+		}
+	}
+	if a.MaxCount < 0 {
+		return errors.New("max_count must be positive")
+	}
+	return nil
+}
+
+// CaptchaConfig configures the optional captcha check
+// (`[endpoints.captcha]`). Form-mode only.
+type CaptchaConfig struct {
+	// Provider is the captcha service. Only "turnstile" in this release.
+	Provider string `toml:"provider"`
+
+	// SecretKey is the provider secret used for server-side verification.
+	// Never sent to the client.
+	SecretKey string `toml:"secret_key"`
+
+	// OnProviderError selects behavior when the provider can't be reached:
+	// "closed" (default) rejects the submission; "open" allows it. A
+	// captcha that fails open is weak, so closed is the default; fail-open
+	// events increment posthorn_check_failed_open_total{check="captcha"}.
+	OnProviderError string `toml:"on_provider_error"`
+
+	// Timeout per verification. Default 3s.
+	Timeout Duration `toml:"timeout"`
+
+	// BaseURL overrides the siteverify endpoint (testing / self-hosted).
+	BaseURL string `toml:"base_url"`
+}
+
+// ProofOfBrowserConfig configures the proof-of-browser check
+// (`[endpoints.proof_of_browser]`). Its presence enables the check.
+// Posthorn serves a challenge token from a GET on the endpoint; the
+// operator embeds a small script that fetches it and injects it as the
+// `_pob_token` field before submit. Form-mode only (ADR-18).
+type ProofOfBrowserConfig struct {
+	// Secret is the HMAC key for the challenge token. Optional: when
+	// empty, Posthorn generates a random one at startup (fine for a
+	// single replica). Set it explicitly for multi-replica deployments so
+	// every replica verifies the same tokens; ≥16 bytes when set.
+	Secret string `toml:"secret"`
+
+	// TTL is the token lifetime. Default 30m.
+	TTL Duration `toml:"ttl"`
+
+	// MinAge, when set, rejects a token submitted sooner than this after
+	// it was issued — a time-trap for bots that fetch-then-submit
+	// instantly. Must be less than the effective TTL.
+	MinAge Duration `toml:"min_age"`
+}
+
+// ReputationConfig configures the optional reputation check
+// (`[endpoints.reputation]`). Form-mode only.
+type ReputationConfig struct {
+	// Provider is the reputation source. Only "stopforumspam" in v1.
+	Provider string `toml:"provider"`
+
+	// BaseURL overrides the provider endpoint. Empty uses StopForumSpam's
+	// public API; set it to a compatible mirror or a privacy proxy.
+	BaseURL string `toml:"base_url"`
+
+	// Check lists which fields to look up: "email", "ip", or both.
+	// Non-empty; unknown entries are a parse error.
+	Check []string `toml:"check"`
+
+	// Confidence is the block threshold (0–100). A looked-up field that
+	// appears in the database with confidence ≥ this blocks the
+	// submission. Default 90.
+	Confidence float64 `toml:"confidence"`
+
+	// FailOpen: on provider error/timeout, allow (true, default) or block
+	// (false). Fail-open keeps a provider outage from blocking real mail.
+	FailOpen *bool `toml:"fail_open"`
+
+	// Timeout per lookup. Default 2s.
+	Timeout Duration `toml:"timeout"`
+
+	// CacheSize / CacheTTL bound the in-memory result cache. Defaults
+	// 10000 / 1h.
+	CacheSize int      `toml:"cache_size"`
+	CacheTTL  Duration `toml:"cache_ttl"`
+}
+
+// validate checks the reputation block. Called only for form-mode
+// endpoints (api-mode rejects the whole block above).
+func (r *ReputationConfig) validate() error {
+	if r.Provider != "stopforumspam" {
+		return fmt.Errorf("provider: only \"stopforumspam\" is supported, got %q", r.Provider)
+	}
+	if len(r.Check) == 0 {
+		return errors.New("check: list at least one of \"email\", \"ip\"")
+	}
+	for _, c := range r.Check {
+		if c != "email" && c != "ip" {
+			return fmt.Errorf("check: unknown value %q (want \"email\" or \"ip\")", c)
+		}
+	}
+	if r.Confidence < 0 || r.Confidence > 100 {
+		return fmt.Errorf("confidence: must be 0–100, got %v", r.Confidence)
+	}
+	if r.Timeout.Std() < 0 {
+		return fmt.Errorf("timeout: must be non-negative, got %v", r.Timeout.Std())
+	}
+	if r.CacheSize < 0 {
+		return fmt.Errorf("cache_size: must be non-negative, got %d", r.CacheSize)
+	}
+	if r.CacheTTL.Std() < 0 {
+		return fmt.Errorf("cache_ttl: must be non-negative, got %v", r.CacheTTL.Std())
+	}
+	return nil
+}
+
+// validate checks the proof_of_browser block. Called only for form-mode
+// endpoints (api-mode rejects the whole block above).
+func (p *ProofOfBrowserConfig) validate() error {
+	if p.Secret != "" {
+		if err := csrf.ValidateSecret([]byte(p.Secret)); err != nil {
+			return err
+		}
+	}
+	if p.TTL.Std() < 0 {
+		return fmt.Errorf("ttl: must be non-negative, got %v", p.TTL.Std())
+	}
+	if p.MinAge.Std() < 0 {
+		return fmt.Errorf("min_age: must be non-negative, got %v", p.MinAge.Std())
+	}
+	// Resolve the effective TTL for the min_age < ttl check (default 30m).
+	ttl := p.TTL.Std()
+	if ttl == 0 {
+		ttl = 30 * time.Minute
+	}
+	if p.MinAge.Std() >= ttl {
+		return fmt.Errorf("min_age (%v) must be less than ttl (%v)", p.MinAge.Std(), ttl)
+	}
+	return nil
+}
+
+// validate checks the captcha block. Called only for form-mode endpoints.
+func (c *CaptchaConfig) validate() error {
+	if c.Provider != "turnstile" {
+		return fmt.Errorf("provider: only \"turnstile\" is supported, got %q", c.Provider)
+	}
+	if c.SecretKey == "" {
+		return errors.New("secret_key: required")
+	}
+	switch c.OnProviderError {
+	case "", "closed", "open":
+		// ok; empty means closed
+	default:
+		return fmt.Errorf("on_provider_error: must be \"closed\" or \"open\", got %q", c.OnProviderError)
+	}
+	if c.Timeout.Std() < 0 {
+		return fmt.Errorf("timeout: must be non-negative, got %v", c.Timeout.Std())
+	}
+	return nil
 }
 
 // TransportConfig is the polymorphic transport block. Type names a concrete
@@ -239,8 +598,12 @@ func resolveEnvVars(raw []byte) ([]byte, error) {
 // Validate checks structural and semantic constraints on a parsed Config.
 // Returns the first error; runs cheap checks before expensive ones.
 func (c *Config) Validate() error {
-	if len(c.Endpoints) == 0 {
-		return errors.New("at least one endpoint required")
+	// An SMTP-listener-only deployment is a first-class shape (the
+	// Ghost/Gitea recipes run exactly this); the HTTP mux still serves
+	// /healthz and /metrics with zero endpoints. Require at least one
+	// ingress of either kind.
+	if len(c.Endpoints) == 0 && c.SMTPListener == nil {
+		return errors.New("at least one ingress required: define [[endpoints]] or [smtp_listener]")
 	}
 
 	seenPaths := map[string]bool{}
@@ -270,6 +633,28 @@ func (c *Config) Validate() error {
 		}
 	}
 
+	if c.Storage != nil {
+		if err := c.Storage.Validate(); err != nil {
+			return fmt.Errorf("storage: %w", err)
+		}
+	}
+
+	// FR82: lifecycle rides the submission log; without storage there is
+	// nothing to correlate events against.
+	if c.Lifecycle != nil {
+		if err := c.Lifecycle.Validate(); err != nil {
+			return fmt.Errorf("lifecycle: %w", err)
+		}
+		if c.Storage == nil {
+			return errors.New("lifecycle: requires a [storage] block (event correlation reads the submission log)")
+		}
+	}
+	for i, ep := range c.Endpoints {
+		if ep.WebhookURL != "" && c.Lifecycle == nil {
+			return fmt.Errorf("endpoints[%d] (%s): webhook_url requires a top-level [lifecycle] block — without event ingestion the callback would never fire", i, ep.Path)
+		}
+	}
+
 	return nil
 }
 
@@ -293,9 +678,55 @@ func (s *SMTPListenerConfig) Validate() error {
 	if s.IdleTimeout.Std() < 0 {
 		return fmt.Errorf("idle_timeout: must be non-negative, got %v", s.IdleTimeout.Std())
 	}
+	if s.MaxConnections < 0 {
+		return fmt.Errorf("max_connections: must be non-negative, got %d", s.MaxConnections)
+	}
+	if s.MaxConnectionsPerIP < 0 {
+		return fmt.Errorf("max_connections_per_ip: must be non-negative, got %d", s.MaxConnectionsPerIP)
+	}
+	// #41: with auth_required = "none" the sender allowlist is the only
+	// gate, so refuse a bind address we can't verify as private unless
+	// the operator explicitly asserts the network is trusted. Fail-closed
+	// at parse time per the ADR-10 footgun philosophy: better a startup
+	// error with a fix in it than a silently open relay.
+	if s.AuthRequired == "none" && !s.TrustedNetwork {
+		if err := validatePrivateBind(s.Listen); err != nil {
+			return fmt.Errorf("auth_required = \"none\": %w — bind to a loopback/private address, require auth, or set trusted_network = true if the listener is reachable only from a trusted network (Docker bridge with no port exposure, VPN, firewall)", err)
+		}
+	}
 	return nil
 }
 
+// validatePrivateBind returns an error when the listen address is not
+// verifiably private: empty host / unspecified IP (binds all
+// interfaces), a public IP, or a hostname we can't classify. Loopback,
+// RFC1918/ULA-private, and link-local addresses pass, as does the
+// literal "localhost".
+func validatePrivateBind(listen string) error {
+	host, _, err := net.SplitHostPort(listen)
+	if err != nil {
+		return fmt.Errorf("listen %q: %v", listen, err)
+	}
+	if host == "" {
+		return fmt.Errorf("listen %q binds all interfaces", listen)
+	}
+	if strings.EqualFold(host, "localhost") {
+		return nil
+	}
+	ip, err := netip.ParseAddr(host)
+	if err != nil {
+		// A hostname we can't classify without resolving — fail closed.
+		return fmt.Errorf("listen host %q is not an IP address; cannot verify it is private", host)
+	}
+	if ip.IsUnspecified() {
+		return fmt.Errorf("listen %q binds all interfaces", listen)
+	}
+	if ip.IsLoopback() || ip.IsPrivate() || ip.IsLinkLocalUnicast() {
+		return nil
+	}
+	return fmt.Errorf("listen address %q is public", host)
+}
+
 // EffectiveRequireTLS resolves the *bool RequireTLS to a concrete value.
 // Unset (nil) defaults to true — STARTTLS-required is the documented
 // production default; operators opt out by explicitly setting
@@ -339,6 +770,42 @@ func (e *EndpointConfig) Validate() error {
 		return errors.New("body is required")
 	}
 
+	// FR71/FR72: body_format enum and the text_body pairing rule. An
+	// explicit fallback template on a text endpoint is a config the
+	// operator misunderstands — reject loudly rather than ignore.
+	switch e.BodyFormat {
+	case "", BodyFormatText, BodyFormatHTML:
+		// valid
+	default:
+		return fmt.Errorf("body_format: must be %q or %q, got %q", BodyFormatText, BodyFormatHTML, e.BodyFormat)
+	}
+	if e.TextBody != "" && e.BodyFormat != BodyFormatHTML {
+		return errors.New("text_body: only valid when body_format = \"html\" (text endpoints render body directly; there is no fallback part)")
+	}
+
+	// FR84: webhook callback pairing. The secret gate is ≥16 bytes —
+	// HMAC with a short secret is decorative (proof_of_browser
+	// precedent).
+	if e.WebhookURL != "" {
+		u, err := url.Parse(e.WebhookURL)
+		if err != nil || (u.Scheme != "http" && u.Scheme != "https") || u.Host == "" {
+			return fmt.Errorf("webhook_url: must be an absolute http(s) URL, got %q", e.WebhookURL)
+		}
+		if len(e.WebhookSecret) < 16 {
+			return errors.New("webhook_secret: required with webhook_url and must be at least 16 bytes")
+		}
+	}
+	if e.WebhookSecret != "" && e.WebhookURL == "" {
+		return errors.New("webhook_secret: only valid alongside webhook_url")
+	}
+
+	// FR90/FR91: attachments block (fail-closed).
+	if e.Attachments != nil {
+		if err := e.Attachments.Validate(); err != nil {
+			return fmt.Errorf("attachments: %w", err)
+		}
+	}
+
 	if err := e.Transport.Validate(); err != nil {
 		return fmt.Errorf("transport: %w", err)
 	}
@@ -383,6 +850,15 @@ func (e *EndpointConfig) Validate() error {
 		if e.CSRFSecret != "" {
 			return errors.New("csrf_secret: not valid on auth=\"api-key\" endpoints (api-mode callers are server-to-server; CSRF defense is form-mode only)")
 		}
+		if e.Reputation != nil {
+			return errors.New("reputation: not valid on auth=\"api-key\" endpoints (form-mode only in v1.1)")
+		}
+		if e.ProofOfBrowser != nil {
+			return errors.New("proof_of_browser: not valid on auth=\"api-key\" endpoints (server-to-server callers don't run a browser)")
+		}
+		if e.Captcha != nil {
+			return errors.New("captcha: not valid on auth=\"api-key\" endpoints (server-to-server callers don't solve captchas)")
+		}
 		// FR42: idempotency_cache_size must be positive when set; zero
 		// means "use the default" (handler-side resolution).
 		if e.IdempotencyCacheSize < 0 {
@@ -409,6 +885,21 @@ func (e *EndpointConfig) Validate() error {
 		if e.CSRFTokenTTL.Std() < 0 {
 			return fmt.Errorf("csrf_token_ttl: must be non-negative, got %v", e.CSRFTokenTTL.Std())
 		}
+		if e.Reputation != nil {
+			if err := e.Reputation.validate(); err != nil {
+				return fmt.Errorf("reputation: %w", err)
+			}
+		}
+		if e.ProofOfBrowser != nil {
+			if err := e.ProofOfBrowser.validate(); err != nil {
+				return fmt.Errorf("proof_of_browser: %w", err)
+			}
+		}
+		if e.Captcha != nil {
+			if err := e.Captcha.validate(); err != nil {
+				return fmt.Errorf("captcha: %w", err)
+			}
+		}
 	}
 
 	// NFR4: explicitly-empty allowed_origins is a misconfiguration.
diff --git a/core/gateway/attachments.go b/core/gateway/attachments.go
new file mode 100644
index 0000000..d7a8833
--- /dev/null
+++ b/core/gateway/attachments.go
@@ -0,0 +1,193 @@
+package gateway
+
+import (
+	"encoding/base64"
+	"fmt"
+	"io"
+	"mime"
+	"net/http"
+	"strings"
+
+	"github.com/craigmccaskill/posthorn/config"
+	"github.com/craigmccaskill/posthorn/spam"
+	"github.com/craigmccaskill/posthorn/transport"
+)
+
+// Attachment ingestion (FR90/FR91, ADR-25). Both HTTP doors normalize
+// to []transport.Attachment through the same sniff-and-enforce gate:
+// form-mode multipart file parts, api-mode base64 entries. The SMTP
+// listener does not ingest attachments in v2.0 (demand-gated).
+
+// attachmentPolicy is the parsed, enforceable form of
+// config.AttachmentsConfig.
+type attachmentPolicy struct {
+	allowed  []string // lowercase "type/subtype" or "type/*"
+	maxCount int
+	maxTotal int64
+}
+
+func newAttachmentPolicy(cfg *config.AttachmentsConfig) (*attachmentPolicy, error) {
+	if cfg == nil {
+		return nil, nil
+	}
+	total, err := spam.ParseSize(cfg.EffectiveMaxTotalSize())
+	if err != nil {
+		return nil, fmt.Errorf("attachments: max_total_size: %w", err)
+	}
+	return &attachmentPolicy{
+		allowed:  cfg.AllowedTypes,
+		maxCount: cfg.EffectiveMaxCount(),
+		maxTotal: total,
+	}, nil
+}
+
+// sniffType returns the detected media type of data with parameters
+// stripped ("text/plain; charset=utf-8" → "text/plain"). Detection uses
+// the actual bytes (http.DetectContentType) — the client's declared
+// type is never consulted for authorization (ADR-25).
+func sniffType(data []byte) string {
+	detected := http.DetectContentType(data)
+	mediaType, _, err := mime.ParseMediaType(detected)
+	if err != nil {
+		return "application/octet-stream"
+	}
+	return mediaType
+}
+
+// permitted reports whether sniffed matches the allowlist.
+func (p *attachmentPolicy) permitted(sniffed string) bool {
+	family := sniffed[:strings.IndexByte(sniffed, '/')+1] + "*"
+	for _, pat := range p.allowed {
+		if pat == sniffed || pat == family {
+			return true
+		}
+	}
+	return false
+}
+
+// attachmentError is a per-file 422 reason, keyed for the validation
+// response's field-error map.
+type attachmentError struct {
+	Name   string
+	Reason string
+}
+
+// vet enforces count, total size, and the sniffed-type allowlist over
+// candidate files. Returns the accepted attachments (content types
+// rewritten to the sniffed value) or the violations.
+func (p *attachmentPolicy) vet(files []transport.Attachment) ([]transport.Attachment, []attachmentError) {
+	var errs []attachmentError
+	if len(files) > p.maxCount {
+		errs = append(errs, attachmentError{
+			Name:   "attachments",
+			Reason: fmt.Sprintf("too many files: %d exceeds max_count %d", len(files), p.maxCount),
+		})
+		return nil, errs
+	}
+	var total int64
+	out := make([]transport.Attachment, 0, len(files))
+	for _, f := range files {
+		total += int64(len(f.Data))
+		sniffed := sniffType(f.Data)
+		if !p.permitted(sniffed) {
+			errs = append(errs, attachmentError{
+				Name:   f.Filename,
+				Reason: fmt.Sprintf("content type %q not in allowed_types", sniffed),
+			})
+			continue
+		}
+		f.ContentType = sniffed
+		out = append(out, f)
+	}
+	if total > p.maxTotal {
+		errs = append(errs, attachmentError{
+			Name:   "attachments",
+			Reason: fmt.Sprintf("total size %d bytes exceeds max_total_size %d", total, p.maxTotal),
+		})
+	}
+	if len(errs) > 0 {
+		return nil, errs
+	}
+	return out, nil
+}
+
+// collectMultipartFiles reads every file part of a parsed multipart
+// form into candidate attachments. Caller has already bounded the
+// request body (MaxBytesReader), so reads here are bounded too.
+func collectMultipartFiles(r *http.Request) ([]transport.Attachment, error) {
+	if r.MultipartForm == nil {
+		return nil, nil
+	}
+	var out []transport.Attachment
+	for _, headers := range r.MultipartForm.File {
+		for _, fh := range headers {
+			f, err := fh.Open()
+			if err != nil {
+				return nil, fmt.Errorf("open uploaded file %q: %w", fh.Filename, err)
+			}
+			data, err := io.ReadAll(f)
+			_ = f.Close()
+			if err != nil {
+				return nil, fmt.Errorf("read uploaded file %q: %w", fh.Filename, err)
+			}
+			out = append(out, transport.Attachment{
+				Filename: sanitizeFilename(fh.Filename),
+				Data:     data,
+			})
+		}
+	}
+	return out, nil
+}
+
+// apiAttachment is the api-mode JSON shape (FR90):
+// {"filename": ..., "content_type": ..., "data": "<base64>"}.
+// content_type is accepted for caller convenience but ignored — the
+// sniffed type is authoritative (ADR-25).
+type apiAttachment struct {
+	Filename    string `json:"filename"`
+	ContentType string `json:"content_type"`
+	Data        string `json:"data"`
+}
+
+// decodeAPIAttachments converts the raw "attachments" JSON value into
+// candidate attachments. Returns a client-visible error on shape or
+// base64 problems.
+func decodeAPIAttachments(entries []apiAttachment) ([]transport.Attachment, error) {
+	out := make([]transport.Attachment, 0, len(entries))
+	for i, e := range entries {
+		if e.Filename == "" {
+			return nil, &clientVisibleError{fmt.Sprintf("attachments[%d]: filename is required", i)}
+		}
+		if e.Data == "" {
+			return nil, &clientVisibleError{fmt.Sprintf("attachments[%d]: data is required", i)}
+		}
+		raw, err := base64.StdEncoding.DecodeString(e.Data)
+		if err != nil {
+			return nil, &clientVisibleError{fmt.Sprintf("attachments[%d]: data is not valid base64", i)}
+		}
+		out = append(out, transport.Attachment{
+			Filename: sanitizeFilename(e.Filename),
+			Data:     raw,
+		})
+	}
+	return out, nil
+}
+
+// sanitizeFilename strips path separators and control characters from a
+// submitter-supplied filename — it is display/parameter material only,
+// never a filesystem path and never raw header bytes (NFR1).
+func sanitizeFilename(name string) string {
+	if i := strings.LastIndexAny(name, "/\\"); i >= 0 {
+		name = name[i+1:]
+	}
+	clean := strings.Map(func(r rune) rune {
+		if r < 0x20 || r == 0x7f {
+			return -1
+		}
+		return r
+	}, name)
+	if clean == "" {
+		clean = "attachment"
+	}
+	return clean
+}
diff --git a/core/gateway/handler.go b/core/gateway/handler.go
index 6cac7bb..419738d 100644
--- a/core/gateway/handler.go
+++ b/core/gateway/handler.go
@@ -10,27 +10,33 @@ package gateway
 import (
 	"bytes"
 	"context"
+	"crypto/rand"
 	"crypto/subtle"
 	"encoding/json"
 	"errors"
 	"fmt"
 	"io"
 	"log/slog"
+	"mime"
 	"net/http"
 	"net/netip"
 	"net/url"
+	"slices"
 	"strconv"
 	"strings"
 	"time"
 
+	"github.com/craigmccaskill/posthorn/captcha"
 	"github.com/craigmccaskill/posthorn/config"
 	"github.com/craigmccaskill/posthorn/csrf"
 	"github.com/craigmccaskill/posthorn/idempotency"
 	"github.com/craigmccaskill/posthorn/log"
 	"github.com/craigmccaskill/posthorn/metrics"
 	"github.com/craigmccaskill/posthorn/ratelimit"
+	"github.com/craigmccaskill/posthorn/reputation"
 	"github.com/craigmccaskill/posthorn/response"
 	"github.com/craigmccaskill/posthorn/spam"
+	"github.com/craigmccaskill/posthorn/storage"
 	"github.com/craigmccaskill/posthorn/template"
 	"github.com/craigmccaskill/posthorn/transport"
 	"github.com/craigmccaskill/posthorn/validate"
@@ -46,22 +52,16 @@ const defaultEmailField = "email"
 // overridable — see ADR-11 for the safety reasoning.
 const toOverrideField = "to_override"
 
-// Retry timing — declared as vars so tests can override without
-// waiting full real-time delays. Production never mutates these.
-var (
-	// requestTimeout is the hard upper bound on a single submission's
-	// processing time, including any retries (FR22).
-	requestTimeout = 10 * time.Second
-
-	// transientRetryDelay is how long the handler waits before retrying
-	// a transient transport failure (FR19).
-	transientRetryDelay = 1 * time.Second
-
-	// rateLimitedRetryDelay is how long the handler waits before retrying
-	// a 429 from the upstream provider (FR20). Longer than transient
-	// because the upstream is asking us to slow down.
-	rateLimitedRetryDelay = 5 * time.Second
-)
+// attachmentsField is the structural api-mode JSON key for file
+// attachments (FR90) — never a template field.
+const attachmentsField = "attachments"
+
+// requestTimeout is the hard upper bound on a single submission's
+// processing time, including any retries (FR22). Declared as a var so
+// tests can override; production never mutates it. The retry delays
+// themselves live in the transport package (transport.SendWithRetry),
+// shared with the SMTP ingress per issue #59.
+var requestTimeout = 10 * time.Second
 
 // Handler accepts form submissions and forwards them via a Transport.
 //
@@ -72,18 +72,41 @@ type Handler struct {
 	cfg                  config.EndpointConfig
 	transport            transport.Transport
 	renderer             *template.Renderer
+	storageGate          *storage.Gate      // nil = no [storage]; v1.x behavior
 	limiter              *ratelimit.Limiter // nil if rate_limit not configured
 	authFailLimiter      *ratelimit.Limiter // nil on form-mode endpoints; per-IP brute-force defense for api-mode 401s
-	idemCache            *idempotency.Cache // nil on form-mode endpoints
+	idemCache            idempotency.Cacher // nil on form-mode endpoints; Durable when storage attached (FR81)
 	trustedProxies       []netip.Prefix
-	emailField           string // resolved at construction (cfg.EmailField or default)
-	maxBodySize          int64  // 0 = no cap
-	logFailedSubmissions bool   // resolved at construction (default true)
-	csrfTokenTTL         time.Duration // resolved at construction (cfg.CSRFTokenTTL or default)
+	emailField           string            // resolved at construction (cfg.EmailField or default)
+	maxBodySize          int64             // 0 = no cap
+	logFailedSubmissions bool              // resolved at construction (default true)
+	csrfTokenTTL         time.Duration     // resolved at construction (cfg.CSRFTokenTTL or default)
+	attachPolicy         *attachmentPolicy // nil = attachments not opted in (FR90)
 	logger               *slog.Logger
 	recorder             *metrics.Recorder // nil = no-op (default)
+
+	// Spam-check pipeline, built once from config (form mode only). Header
+	// checks run pre-parse/pre-rate-limit (origin, ...); form checks run
+	// post-parse (honeypot, csrf, ...). Each returns a spam.Verdict the
+	// handler renders through one mapping (applySpamVerdict), so adding a
+	// check is a new builder entry, not another inline block in ServeHTTP.
+	headerChecks []headerCheck
+	formChecks   []formCheck
+
+	// pob serves the proof-of-browser challenge (a GET on the endpoint);
+	// nil unless [endpoints.proof_of_browser] is configured. The matching
+	// verify check lives in formChecks.
+	pob *pobGate
 }
 
+// headerCheck inspects the request before the body is parsed (headers, IP).
+type headerCheck func(*http.Request) spam.Verdict
+
+// formCheck inspects the parsed form after the body is read. It receives
+// the client IP and a context so checks that make a network call
+// (reputation, captcha) can look up the submitter and honor cancellation.
+type formCheck func(ctx context.Context, form url.Values, clientIP string) spam.Verdict
+
 // defaultAuthFailureBudget caps brute-force attempts against api-mode
 // endpoints. Token bucket per client IP: defaultAuthFailureBudget tokens
 // total, refilling over defaultAuthFailureInterval. Each failed auth
@@ -98,6 +121,105 @@ const (
 // zero (operator didn't set it). One hour matches FR57's stated default.
 const defaultCSRFTokenTTL = time.Hour
 
+// Proof-of-browser (#45, ADR-18): a JS-gated submit token. pobTokenField
+// is the hidden form field the operator's inline script populates from
+// the challenge endpoint. defaultPOBTokenTTL matches the issue's default.
+const (
+	pobTokenField      = "_pob_token"
+	defaultPOBTokenTTL = 30 * time.Minute
+)
+
+// errPOBTooNew is the min-age (time-trap) rejection.
+var errPOBTooNew = errors.New("proof-of-browser token submitted too soon after issuance")
+
+// pobGate issues and verifies proof-of-browser tokens. It reuses the
+// CSRF HMAC-timestamp machinery (ADR-18: same token format, different
+// issuer — Posthorn issues via the challenge endpoint rather than the
+// operator at render time) and adds an optional minimum-age floor.
+type pobGate struct {
+	secret []byte
+	ttl    time.Duration
+	minAge time.Duration
+}
+
+func (p *pobGate) issue(now time.Time) string { return csrf.Issue(p.secret, now) }
+
+func (p *pobGate) verify(token string, now time.Time) error {
+	if err := csrf.Verify(token, p.secret, p.ttl, now); err != nil {
+		return err
+	}
+	if p.minAge > 0 {
+		// Verify passed, so the token is "<unix>.<hmac>" with a valid
+		// timestamp; re-parse it for the age check.
+		tsStr := token[:strings.IndexByte(token, '.')]
+		unix, err := strconv.ParseInt(tsStr, 10, 64)
+		if err != nil {
+			return err
+		}
+		if now.Sub(time.Unix(unix, 0)) < p.minAge {
+			return errPOBTooNew
+		}
+	}
+	return nil
+}
+
+// turnstileField is the form field Cloudflare Turnstile's widget writes
+// its response token into (#33).
+const turnstileField = "cf-turnstile-response"
+
+// buildCaptchaCheck builds the Turnstile form check, or returns nil when
+// unconfigured. On a provider/transport error it fails closed by default
+// (silent reject) or open (allow, metered) per on_provider_error.
+func buildCaptchaCheck(cfg *config.CaptchaConfig) (formCheck, error) {
+	if cfg == nil {
+		return nil, nil
+	}
+	v, err := captcha.New(captcha.Config{
+		BaseURL: cfg.BaseURL,
+		Secret:  cfg.SecretKey,
+		Timeout: cfg.Timeout.Std(),
+	})
+	if err != nil {
+		return nil, err
+	}
+	failClosed := cfg.OnProviderError != "open" // default closed
+	return func(ctx context.Context, form url.Values, clientIP string) spam.Verdict {
+		err := v.Verify(ctx, form.Get(turnstileField), clientIP)
+		switch {
+		case err == nil:
+			return spam.Verdict{}
+		case errors.Is(err, captcha.ErrFailed):
+			// Silent 200 (NFR5 parity) so a bot can't tell it was caught.
+			return spam.Verdict{Blocked: true, Silent: true, Kind: "captcha"}
+		case failClosed:
+			return spam.Verdict{Blocked: true, Silent: true, Kind: "captcha", Reason: "provider error (fail-closed)"}
+		default:
+			// Fail open: allow, but meter the bypass.
+			return spam.Verdict{Kind: "captcha", Reason: err.Error(), FailedOpen: true}
+		}
+	}, nil
+}
+
+// buildPOBGate constructs the proof-of-browser gate, generating a random
+// secret when the operator didn't set one (single-replica zero-config).
+func buildPOBGate(cfg *config.ProofOfBrowserConfig) (*pobGate, error) {
+	if cfg == nil {
+		return nil, nil
+	}
+	secret := []byte(cfg.Secret)
+	if len(secret) == 0 {
+		secret = make([]byte, 32)
+		if _, err := rand.Read(secret); err != nil {
+			return nil, fmt.Errorf("generate secret: %w", err)
+		}
+	}
+	ttl := cfg.TTL.Std()
+	if ttl == 0 {
+		ttl = defaultPOBTokenTTL
+	}
+	return &pobGate{secret: secret, ttl: ttl, minAge: cfg.MinAge.Std()}, nil
+}
+
 // Option configures a Handler at construction time.
 type Option func(*Handler)
 
@@ -154,8 +276,24 @@ func New(cfg config.EndpointConfig, t transport.Transport, opts ...Option) (*Han
 		// FR57: the CSRF token field is structural, not template content.
 		reserved = append(reserved, csrf.TokenField)
 	}
+	if cfg.ProofOfBrowser != nil {
+		// The proof-of-browser token field is structural (#45).
+		reserved = append(reserved, pobTokenField)
+	}
+	if cfg.Captcha != nil {
+		// The Turnstile response field is structural (#33).
+		reserved = append(reserved, turnstileField)
+	}
 
-	renderer, err := template.NewRenderer(cfg.Subject, cfg.Body, reserved)
+	// FR71: body_format selects the render mode. HTML endpoints get the
+	// auto-escaping html/template path plus a text fallback (ADR-19).
+	var renderer *template.Renderer
+	var err error
+	if cfg.BodyFormat == config.BodyFormatHTML {
+		renderer, err = template.NewHTMLRenderer(cfg.Subject, cfg.Body, cfg.TextBody, reserved)
+	} else {
+		renderer, err = template.NewRenderer(cfg.Subject, cfg.Body, reserved)
+	}
 	if err != nil {
 		return nil, fmt.Errorf("gateway: %w", err)
 	}
@@ -163,6 +301,12 @@ func New(cfg config.EndpointConfig, t transport.Transport, opts ...Option) (*Han
 	// max_body_size defaults to 1 MB when unset — safe-by-default so a
 	// stray unconfigured endpoint can't be DoS'd by streaming an unbounded
 	// body. Operators bump it up for large form uploads.
+	// FR90/FR91: attachment policy, parsed once.
+	attachPolicy, err := newAttachmentPolicy(cfg.Attachments)
+	if err != nil {
+		return nil, fmt.Errorf("gateway: %w", err)
+	}
+
 	rawMaxBodySize := cfg.MaxBodySize
 	if rawMaxBodySize == "" {
 		rawMaxBodySize = "1MB"
@@ -171,6 +315,17 @@ func New(cfg config.EndpointConfig, t transport.Transport, opts ...Option) (*Han
 	if err != nil {
 		return nil, fmt.Errorf("gateway: max_body_size: %w", err)
 	}
+	if attachPolicy != nil {
+		if cfg.MaxBodySize == "" {
+			// Unset max_body_size on an attachment endpoint defaults to
+			// the attachment budget plus 1MB of form headroom — the 1MB
+			// default would reject every payload the operator just
+			// opted into (FR91).
+			maxBody = attachPolicy.maxTotal + 1<<20
+		} else if maxBody < attachPolicy.maxTotal {
+			return nil, fmt.Errorf("gateway: max_body_size (%d bytes) is smaller than attachments.max_total_size (%d bytes) — every allowed attachment set would be rejected at the body cap", maxBody, attachPolicy.maxTotal)
+		}
+	}
 
 	prefixes, err := ratelimit.ParsePrefixes(cfg.TrustedProxies)
 	if err != nil {
@@ -222,6 +377,21 @@ func New(cfg config.EndpointConfig, t transport.Transport, opts ...Option) (*Han
 		csrfTTL = defaultCSRFTokenTTL
 	}
 
+	repChecker, err := buildReputationChecker(cfg.Reputation)
+	if err != nil {
+		return nil, fmt.Errorf("gateway: reputation: %w", err)
+	}
+
+	pob, err := buildPOBGate(cfg.ProofOfBrowser)
+	if err != nil {
+		return nil, fmt.Errorf("gateway: proof_of_browser: %w", err)
+	}
+
+	captchaCheck, err := buildCaptchaCheck(cfg.Captcha)
+	if err != nil {
+		return nil, fmt.Errorf("gateway: captcha: %w", err)
+	}
+
 	h := &Handler{
 		cfg:                  cfg,
 		transport:            t,
@@ -234,7 +404,11 @@ func New(cfg config.EndpointConfig, t transport.Transport, opts ...Option) (*Han
 		maxBodySize:          maxBody,
 		logFailedSubmissions: logFailed,
 		csrfTokenTTL:         csrfTTL,
+		attachPolicy:         attachPolicy,
 		logger:               log.Discard(), // overridable via WithLogger
+		headerChecks:         buildHeaderChecks(cfg),
+		pob:                  pob,
+		formChecks:           buildFormChecks(cfg, csrfTTL, emailField, repChecker, pob, captchaCheck),
 	}
 	for _, opt := range opts {
 		opt(h)
@@ -242,6 +416,179 @@ func New(cfg config.EndpointConfig, t transport.Transport, opts ...Option) (*Han
 	return h, nil
 }
 
+// buildHeaderChecks assembles the pre-parse spam checks from config. Each
+// entry closes over its config so ServeHTTP just iterates. Form-mode
+// fields (allowed_origins) are empty on api-mode endpoints (rejected at
+// parse per ADR-10), so this returns nil there.
+func buildHeaderChecks(cfg config.EndpointConfig) []headerCheck {
+	var checks []headerCheck
+	if len(cfg.AllowedOrigins) > 0 {
+		allowed := cfg.AllowedOrigins
+		checks = append(checks, func(r *http.Request) spam.Verdict {
+			origin, referer := spam.ExtractOriginAndReferer(r)
+			if result, reason := spam.CheckOrigin(origin, referer, allowed); result == spam.HardReject {
+				v := spam.Blocks("origin")
+				v.Reason = reason
+				return v
+			}
+			return spam.Verdict{}
+		})
+	}
+	return checks
+}
+
+// buildReputationChecker constructs the StopForumSpam checker from the
+// endpoint's reputation config, or returns nil when unconfigured.
+func buildReputationChecker(cfg *config.ReputationConfig) (*reputation.Checker, error) {
+	if cfg == nil {
+		return nil, nil
+	}
+	failOpen := true // default; keeps a provider outage from blocking real mail
+	if cfg.FailOpen != nil {
+		failOpen = *cfg.FailOpen
+	}
+	confidence := cfg.Confidence
+	if confidence == 0 {
+		confidence = 90
+	}
+	return reputation.New(reputation.Config{
+		BaseURL:    cfg.BaseURL,
+		CheckEmail: slices.Contains(cfg.Check, "email"),
+		CheckIP:    slices.Contains(cfg.Check, "ip"),
+		Threshold:  confidence,
+		FailOpen:   failOpen,
+		Timeout:    cfg.Timeout.Std(),
+		CacheSize:  cfg.CacheSize,
+		CacheTTL:   cfg.CacheTTL.Std(),
+	})
+}
+
+// buildFormChecks assembles the post-parse spam checks from config.
+func buildFormChecks(cfg config.EndpointConfig, csrfTTL time.Duration, emailField string, rep *reputation.Checker, pob *pobGate, captchaCheck formCheck) []formCheck {
+	var checks []formCheck
+	if cfg.Honeypot != "" {
+		field := cfg.Honeypot
+		checks = append(checks, func(_ context.Context, form url.Values, _ string) spam.Verdict {
+			if spam.CheckHoneypot(form, field) == spam.SilentReject {
+				// Silent 200 so a bot can't tell rejection from success.
+				return spam.Verdict{Blocked: true, Silent: true, Kind: "honeypot"}
+			}
+			return spam.Verdict{}
+		})
+	}
+	if cfg.CSRFSecret != "" {
+		secret := []byte(cfg.CSRFSecret)
+		checks = append(checks, func(_ context.Context, form url.Values, _ string) spam.Verdict {
+			token := form.Get(csrf.TokenField)
+			if err := csrf.Verify(token, secret, csrfTTL, time.Now()); err != nil {
+				return spam.Verdict{Blocked: true, Kind: "csrf", Event: "csrf_rejected", Reason: err.Error()}
+			}
+			return spam.Verdict{}
+		})
+	}
+	if pob != nil {
+		// Proof-of-browser (#45): the submission must carry a valid
+		// challenge token, which only the page JavaScript can fetch.
+		// Cheap local HMAC check — runs before the network reputation call.
+		checks = append(checks, func(_ context.Context, form url.Values, _ string) spam.Verdict {
+			if err := pob.verify(form.Get(pobTokenField), time.Now()); err != nil {
+				return spam.Verdict{Blocked: true, Kind: "proof_of_browser", Event: "pob_rejected", Reason: err.Error()}
+			}
+			return spam.Verdict{}
+		})
+	}
+	if captchaCheck != nil {
+		// Turnstile verification (#33): the escalation tier for JS-capable
+		// bots. Network call; runs after the cheap local checks.
+		checks = append(checks, captchaCheck)
+	}
+	if rep != nil {
+		// Reputation lookup on the submitter email + client IP (#44).
+		// Content-agnostic — targets repeat form-spam identities. Runs
+		// last among form checks: it's the only one that makes a network
+		// call, so the free local checks short-circuit before it.
+		checks = append(checks, func(ctx context.Context, form url.Values, clientIP string) spam.Verdict {
+			res := rep.Check(ctx, form.Get(emailField), clientIP)
+			if res.Blocked {
+				return spam.Verdict{Blocked: true, Kind: "reputation", Reason: res.Reason}
+			}
+			if res.FailedOpen {
+				// Not blocked, but record the outage bypass.
+				return spam.Verdict{Kind: "reputation", Reason: res.Reason, FailedOpen: true}
+			}
+			return spam.Verdict{}
+		})
+	}
+	return checks
+}
+
+// serveChallenge answers a GET on a proof-of-browser endpoint with a
+// fresh token as JSON. When allowed_origins is configured, it enforces
+// the same origin allow-list so tokens can't be farmed from other sites;
+// it echoes an allowed Origin for CORS so a cross-origin form fetch can
+// read the token.
+func (h *Handler) serveChallenge(w http.ResponseWriter, r *http.Request) {
+	origin := r.Header.Get("Origin")
+	if origin != "" && len(h.cfg.AllowedOrigins) > 0 {
+		if res, _ := spam.CheckOrigin(origin, "", h.cfg.AllowedOrigins); res == spam.HardReject {
+			http.Error(w, "forbidden", http.StatusForbidden)
+			return
+		}
+	}
+	if origin != "" {
+		w.Header().Set("Access-Control-Allow-Origin", origin)
+		w.Header().Set("Vary", "Origin")
+	}
+	w.Header().Set("Content-Type", "application/json; charset=utf-8")
+	w.Header().Set("Cache-Control", "no-store")
+	_ = json.NewEncoder(w).Encode(map[string]string{"token": h.pob.issue(time.Now())})
+}
+
+// applySpamVerdict renders a blocking Verdict as the log line, metric, and
+// HTTP response, and reports whether it handled the request. A passing
+// verdict returns false so ServeHTTP continues. This is the single mapping
+// every spam check flows through.
+func (h *Handler) applySpamVerdict(w http.ResponseWriter, r *http.Request, logger *slog.Logger, v spam.Verdict, clientIP, submissionID string, start time.Time) bool {
+	if !v.Blocked {
+		if v.FailedOpen {
+			// A reputation lookup errored and we fail-open. Not blocked,
+			// but meter the bypass so a sustained outage is visible.
+			logger.Info(v.Kind+"_failed_open",
+				slog.String("kind", v.Kind),
+				slog.String("reason", v.Reason),
+			)
+			h.recorder.CheckFailedOpen(h.cfg.Path, v.Kind)
+		}
+		return false
+	}
+	event := v.Event
+	if event == "" {
+		event = "spam_blocked"
+	}
+	attrs := []any{slog.String("kind", v.Kind)}
+	if v.Reason != "" {
+		attrs = append(attrs, slog.String("reason", v.Reason))
+	}
+	attrs = append(attrs, slog.Int64("latency_ms", time.Since(start).Milliseconds()))
+	if !h.cfg.StripClientIP && clientIP != "" {
+		// Operator forensics parity with rate_limited (FR59 opt-out).
+		attrs = append(attrs, slog.String("client_ip", clientIP))
+	}
+	logger.Info(event, attrs...)
+	h.recorder.SpamBlocked(h.cfg.Path, v.Kind)
+
+	if v.Silent {
+		h.writeSuccessResponse(w, r, response.Success{Status: "ok", SubmissionID: submissionID})
+	} else {
+		status := v.Status
+		if status == 0 {
+			status = http.StatusForbidden
+		}
+		h.writeErrorResponse(w, r, status, "forbidden")
+	}
+	return true
+}
+
 // ServeHTTP implements [net/http.Handler].
 //
 // Pipeline order (per architecture doc §"Request flow"):
@@ -255,6 +602,7 @@ func New(cfg config.EndpointConfig, t transport.Transport, opts ...Option) (*Han
 //  7. Honeypot check   → silent 200 if filled → 200 (silent)
 //  8. Required fields  → all required present and non-empty → 422
 //  9. Email format     → submitter email well-formed → 422
+//
 // 10. Render subject/body, transport.Send (with retries) → 200 or 502
 //
 // Submission lifecycle is logged at every decision point with a
@@ -275,6 +623,13 @@ func (h *Handler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
 		r.Body = http.MaxBytesReader(w, r.Body, h.maxBodySize)
 	}
 
+	// Proof-of-browser challenge: a GET on a PoB-enabled endpoint issues a
+	// fresh token for the page JavaScript to fetch and inject (#45,
+	// ADR-18). Every other non-POST method is still 405.
+	if r.Method == http.MethodGet && h.pob != nil {
+		h.serveChallenge(w, r)
+		return
+	}
 	if r.Method != http.MethodPost {
 		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
 		return
@@ -286,6 +641,7 @@ func (h *Handler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
 	// API mode uses the matched API key (FR35), which requires the auth
 	// check to run before the rate-limit gate.
 	var rateLimitKey string
+	var attachments []transport.Attachment // FR90: populated only on opted-in endpoints
 	if apiMode {
 		// FR34: parse Authorization: Bearer <key>; constant-time match
 		// against api_keys list (NFR19). Failed auth: 401 with no key
@@ -367,23 +723,18 @@ func (h *Handler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
 			return
 		}
 
-		// Origin/Referer check (FR6, NFR4). Form-mode only; API mode is
-		// authenticated so browser CORS defenses do not apply.
-		if len(h.cfg.AllowedOrigins) > 0 {
-			origin, referer := spam.ExtractOriginAndReferer(r)
-			if result, reason := spam.CheckOrigin(origin, referer, h.cfg.AllowedOrigins); result == spam.HardReject {
-				logger.Info("spam_blocked",
-					slog.String("kind", "origin"),
-					slog.String("reason", reason),
-					slog.Int64("latency_ms", time.Since(start).Milliseconds()),
-				)
-				h.recorder.SpamBlocked(h.cfg.Path, "origin")
-				h.writeErrorResponse(w, r, http.StatusForbidden, "forbidden")
+		// Resolve the client IP once: it keys the rate limiter (form mode)
+		// and is the forensics field on every spam-check log line.
+		rateLimitKey = ratelimit.ClientIP(r, h.trustedProxies)
+
+		// Header-phase spam checks (FR6, NFR4). Run before the rate limiter
+		// so a rejection doesn't consume a token. Origin/Referer today;
+		// the pipeline holds any future header/IP checks.
+		for _, check := range h.headerChecks {
+			if h.applySpamVerdict(w, r, logger, check(r), rateLimitKey, submissionID, start) {
 				return
 			}
 		}
-
-		rateLimitKey = ratelimit.ClientIP(r, h.trustedProxies)
 	}
 
 	// Rate limit check (FR8). Bucket key differs by mode (set above).
@@ -411,7 +762,7 @@ func (h *Handler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
 			http.Error(w, "JSON body required (application/json)", http.StatusUnsupportedMediaType)
 			return
 		}
-		values, err := parseJSONBody(r.Body)
+		values, rawAttachments, err := parseJSONBody(r.Body)
 		if err != nil {
 			var maxErr *http.MaxBytesError
 			if errors.As(err, &maxErr) {
@@ -423,12 +774,53 @@ func (h *Handler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
 					fmt.Sprintf("request body too large (limit: %d bytes)", h.maxBodySize))
 				return
 			}
-			http.Error(w, fmt.Sprintf("parse JSON: %v", err), http.StatusBadRequest)
+			// API-shape violations authored by parseJSONBody are echoed
+			// (useful to the authenticated caller); raw decoder internals
+			// stay server-side and the client gets a generic 400 (#42).
+			// The log line always carries the full detail.
+			msg := "malformed request body"
+			var vis *clientVisibleError
+			if errors.As(err, &vis) {
+				msg = vis.msg
+			}
+			logger.Info("body_parse_failed",
+				slog.String("kind", "json"),
+				slog.String("reason", err.Error()),
+				slog.Int64("latency_ms", time.Since(start).Milliseconds()),
+			)
+			h.writeErrorResponse(w, r, http.StatusBadRequest, msg)
 			return
 		}
 		r.Form = values
+		// FR90: api-mode attachments. Not opted in + present → 422; the
+		// caller configured a payload the endpoint won't honor, and
+		// silent dropping is the ADR-10 footgun.
+		if len(rawAttachments) > 0 && h.attachPolicy == nil {
+			h.recorder.ValidationFailed(h.cfg.Path)
+			response.WriteJSON(w, http.StatusUnprocessableEntity,
+				response.Validation(nil, map[string]string{
+					"attachments": "this endpoint does not accept attachments ([endpoints.attachments] not configured)",
+				}))
+			return
+		}
+		if h.attachPolicy != nil && len(rawAttachments) > 0 {
+			candidates, derr := decodeAPIAttachments(rawAttachments)
+			if derr != nil {
+				var vis *clientVisibleError
+				msg := "malformed attachments"
+				if errors.As(derr, &vis) {
+					msg = vis.msg
+				}
+				h.writeErrorResponse(w, r, http.StatusBadRequest, msg)
+				return
+			}
+			var vetOK bool
+			if attachments, vetOK = h.vetAttachments(w, r, candidates); !vetOK {
+				return
+			}
+		}
 	} else {
-		if err := r.ParseForm(); err != nil {
+		if err := h.parseFormBody(r); err != nil {
 			var maxErr *http.MaxBytesError
 			if errors.As(err, &maxErr) {
 				logger.Info("body_too_large",
@@ -439,9 +831,34 @@ func (h *Handler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
 					fmt.Sprintf("request body too large (limit: %d bytes)", h.maxBodySize))
 				return
 			}
-			http.Error(w, fmt.Sprintf("parse form: %v", err), http.StatusBadRequest)
+			// Generic 400; detail logged server-side (#42), see above.
+			logger.Info("body_parse_failed",
+				slog.String("kind", "form"),
+				slog.String("reason", err.Error()),
+				slog.Int64("latency_ms", time.Since(start).Milliseconds()),
+			)
+			h.writeErrorResponse(w, r, http.StatusBadRequest, "malformed request body")
 			return
 		}
+		// FR90: form-mode file parts. Without the opt-in block, files
+		// are dropped exactly as v1.x. With it, they're read, sniffed,
+		// and vetted.
+		if h.attachPolicy != nil && r.MultipartForm != nil {
+			candidates, cerr := collectMultipartFiles(r)
+			if cerr != nil {
+				logger.Info("body_parse_failed",
+					slog.String("kind", "multipart-file"),
+					slog.String("reason", cerr.Error()),
+					slog.Int64("latency_ms", time.Since(start).Milliseconds()),
+				)
+				h.writeErrorResponse(w, r, http.StatusBadRequest, "malformed request body")
+				return
+			}
+			var vetOK bool
+			if attachments, vetOK = h.vetAttachments(w, r, candidates); !vetOK {
+				return
+			}
+		}
 	}
 
 	// Honeypot check (FR5) — silent 200 if triggered so bots can't
@@ -450,32 +867,15 @@ func (h *Handler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
 	// for the same reason: an observant bot inspecting the body must
 	// not be able to tell the two paths apart. Form mode only — API
 	// mode is authenticated and has no browser bots.
-	if !apiMode && spam.CheckHoneypot(r.Form, h.cfg.Honeypot) == spam.SilentReject {
-		logger.Info("spam_blocked",
-			slog.String("kind", "honeypot"),
-			slog.Int64("latency_ms", time.Since(start).Milliseconds()),
-		)
-		h.recorder.SpamBlocked(h.cfg.Path, "honeypot")
-		h.writeSuccessResponse(w, r, response.Success{
-			Status:       "ok",
-			SubmissionID: submissionID,
-		})
-		return
-	}
-
-	// FR57: CSRF check (form-mode only). When csrf_secret is configured,
-	// every submission must carry a verifiable _csrf_token form field.
-	// Failures return 403 with no detail — the structured log line has
-	// the operator-facing reason.
-	if !apiMode && h.cfg.CSRFSecret != "" {
-		token := r.Form.Get(csrf.TokenField)
-		if err := csrf.Verify(token, []byte(h.cfg.CSRFSecret), h.csrfTokenTTL, time.Now()); err != nil {
-			logger.Info("csrf_rejected",
-				slog.String("reason", err.Error()),
-				slog.Int64("latency_ms", time.Since(start).Milliseconds()),
-			)
-			h.writeErrorResponse(w, r, http.StatusForbidden, "forbidden")
-			return
+	// Form-phase spam checks (form mode only): honeypot (silent 200) and
+	// CSRF (403, logged as csrf_rejected), plus any future post-parse
+	// checks (content-shape, reputation, captcha). Each flows through the
+	// same verdict mapping.
+	if !apiMode {
+		for _, check := range h.formChecks {
+			if h.applySpamVerdict(w, r, logger, check(r.Context(), r.Form, rateLimitKey), rateLimitKey, submissionID, start) {
+				return
+			}
 		}
 	}
 
@@ -509,7 +909,13 @@ func (h *Handler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
 		http.Error(w, "submission could not be processed", http.StatusInternalServerError)
 		return
 	}
-	body, err := h.renderer.RenderBody(r.Form)
+	var body, bodyHTML string
+	if h.renderer.HTML() {
+		// FR72: HTML endpoints produce both multipart parts.
+		bodyHTML, body, err = h.renderer.RenderBodyHTML(r.Form)
+	} else {
+		body, err = h.renderer.RenderBody(r.Form)
+	}
 	if err != nil {
 		logger.Error("template_render_failed", slog.String("error", err.Error()))
 		http.Error(w, "submission could not be processed", http.StatusInternalServerError)
@@ -553,10 +959,14 @@ func (h *Handler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
 	}
 
 	msg := transport.Message{
-		From:     h.cfg.From,
-		To:       toAddresses,
-		Subject:  subject,
-		BodyText: body,
+		From:         h.cfg.From,
+		To:           toAddresses,
+		Subject:      subject,
+		BodyText:     body,
+		BodyHTML:     bodyHTML,
+		SubmissionID: submissionID,
+		Fields:       storableFields(r.Form, h.cfg.Honeypot),
+		Attachments:  attachments,
 	}
 
 	// Reply-To header (PRD Open Question 4): when the operator names a
@@ -589,17 +999,77 @@ func (h *Handler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
 				ReplyTo:  msg.ReplyTo,
 				Subject:  msg.Subject,
 				BodyText: msg.BodyText,
+				BodyHTML: msg.BodyHTML,
 			},
 		})
 		return
 	}
 
+	// FR86: drop suppressed recipients before the send. All suppressed →
+	// terminally handled as "suppressed", nothing sent. Lookup failures
+	// fail open (send anyway) — mail first, NFR27.
+	var suppressed map[string]string
+	msg.To, suppressed = h.filterSuppressed(msg.To)
+	if len(suppressed) > 0 {
+		h.recorder.Suppressed(h.cfg.Path, len(suppressed))
+		logger.Info("recipients_suppressed", slog.Int("count", len(suppressed)))
+	}
+	if len(msg.To) == 0 {
+		h.recordSuppressedSubmission(submissionID, msg, r)
+		logger.Info("submission_suppressed",
+			slog.Int64("latency_ms", time.Since(start).Milliseconds()),
+		)
+		h.writeSuccessResponse(w, r, response.Success{
+			Status:       "suppressed",
+			SubmissionID: submissionID,
+			Suppressed:   suppressed,
+		})
+		return
+	}
+
+	// FR77: persist the submission (status "sending") before the send so
+	// a crash mid-send is recoverable (NFR28). Best-effort: a storage
+	// failure degrades, never blocks (NFR27).
+	persisted, queueable := h.recordSubmission(submissionID, msg, r)
+
 	// Send with retry policy (FR19-22) under the request hard timeout.
 	ctx, cancel := context.WithTimeout(r.Context(), requestTimeout)
 	defer cancel()
 
-	result, err := sendWithRetry(ctx, h.transport, msg, logger)
+	result, err := transport.SendWithRetry(ctx, h.transport, msg, logger)
 	if err != nil {
+		// FR78/ADR-21: transient exhaustion with storage available moves
+		// the submission to the background queue instead of dropping it.
+		// Terminal errors never queue — retrying them is noise.
+		if queueable && transport.IsRetryable(err) {
+			if qerr := h.storageGate.Store().Enqueue(submissionID, time.Now()); qerr != nil {
+				h.storageGate.ReportError(qerr)
+			} else {
+				logger.Warn("submission_queued",
+					slog.String("error", err.Error()),
+					slog.Int64("latency_ms", time.Since(start).Milliseconds()),
+				)
+				h.recorder.Queued(h.cfg.Path, h.cfg.Transport.Type)
+				body := response.Success{Status: "queued", SubmissionID: submissionID}
+				if apiMode {
+					// Machine callers can distinguish accepted-later
+					// from sent; 2xx = terminally handled either way.
+					response.WriteJSON(w, http.StatusAccepted, body)
+				} else {
+					// A human submitter can't act on "queued"; Posthorn
+					// is now retrying, which beats v1.x's drop.
+					h.writeSuccessResponse(w, r, body)
+				}
+				return
+			}
+		}
+
+		if persisted {
+			if serr := h.storageGate.Store().MarkStatus(submissionID, storage.StatusFailed, err.Error()); serr != nil {
+				h.storageGate.ReportError(serr)
+			}
+		}
+
 		// Terminal failure — log payload (or just metadata if operator
 		// disabled it) so operators can recover from logs (FR16).
 		if h.logFailedSubmissions {
@@ -620,6 +1090,12 @@ func (h *Handler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
 		return
 	}
 
+	if persisted {
+		if serr := h.storageGate.Store().MarkSent(submissionID, result.MessageID, time.Now()); serr != nil {
+			h.storageGate.ReportError(serr)
+		}
+	}
+
 	latency := time.Since(start)
 	sentAttrs := []any{
 		slog.Int64("latency_ms", latency.Milliseconds()),
@@ -632,9 +1108,136 @@ func (h *Handler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
 	h.writeSuccessResponse(w, r, response.Success{
 		Status:       "ok",
 		SubmissionID: submissionID,
+		Suppressed:   suppressed,
 	})
 }
 
+// filterSuppressed splits recipients into sendable and suppressed
+// (FR86). Without storage, or degraded, everything is sendable — the
+// v1.x path untouched. Lookup errors fail open per-recipient.
+func (h *Handler) filterSuppressed(to []string) (remaining []string, suppressed map[string]string) {
+	g := h.storageGate
+	if g == nil || !g.Healthy() {
+		return to, nil
+	}
+	remaining = make([]string, 0, len(to))
+	for _, addr := range to {
+		sup, ok, err := g.Store().SuppressionFor(addr)
+		if err != nil {
+			g.ReportError(err)
+			remaining = append(remaining, addr)
+			continue
+		}
+		if ok {
+			if suppressed == nil {
+				suppressed = map[string]string{}
+			}
+			suppressed[addr] = sup.Reason
+			continue
+		}
+		remaining = append(remaining, addr)
+	}
+	return remaining, suppressed
+}
+
+// recordSuppressedSubmission logs an all-recipients-suppressed
+// submission (status "suppressed", FR86) in the submission log.
+func (h *Handler) recordSuppressedSubmission(id string, msg transport.Message, r *http.Request) {
+	g := h.storageGate
+	if g == nil || !g.Healthy() {
+		return
+	}
+	sub := storage.Submission{
+		ID:        id,
+		Endpoint:  h.cfg.Path,
+		Transport: h.cfg.Transport.Type,
+		Status:    storage.StatusSuppressed,
+		CreatedAt: time.Now(),
+	}
+	if h.logFailedSubmissions {
+		sub.From = msg.From
+		sub.Subject = msg.Subject
+		sub.BodyText = msg.BodyText
+		sub.BodyHTML = msg.BodyHTML
+		sub.Fields = storableFields(r.Form, h.cfg.Honeypot)
+		if !h.cfg.StripClientIP {
+			sub.ClientIP = ratelimit.ClientIP(r, h.trustedProxies)
+		}
+	}
+	if err := g.Store().RecordSubmission(sub); err != nil {
+		g.ReportError(err)
+	}
+}
+
+// AttachStorage wires the optional storage gate (FR76). Called by
+// cmd/posthorn when a [storage] block is configured; tests attach
+// in-memory gates directly. Nil-safe: without it the handler is v1.x.
+//
+// For api-mode endpoints it also swaps the idempotency backend to the
+// storage-backed Durable (FR81, the ADR-8 seam): same contract, same
+// TTL, restart-survivable. idempotency_cache_size is a capacity for the
+// in-memory backend and is ignored by the durable one.
+func (h *Handler) AttachStorage(gate *storage.Gate) {
+	h.storageGate = gate
+	if h.cfg.Auth == config.AuthAPIKey {
+		h.idemCache = idempotency.NewDurable(gate, h.cfg.Path, idempotency.DefaultTTL)
+	}
+}
+
+// recordSubmission persists the pre-send row (FR77). Returns whether a
+// row was written and whether this submission may enter the retry queue
+// on transient exhaustion. Endpoints with log_failed_submissions =
+// false record metadata only and are never queue-eligible — the
+// operator said "don't persist submitter content on failure," and the
+// queue is exactly that (ADR-21).
+func (h *Handler) recordSubmission(id string, msg transport.Message, r *http.Request) (persisted, queueable bool) {
+	g := h.storageGate
+	if g == nil || !g.Healthy() {
+		return false, false
+	}
+	sub := storage.Submission{
+		ID:        id,
+		Endpoint:  h.cfg.Path,
+		Transport: h.cfg.Transport.Type,
+		Status:    storage.StatusSending,
+		CreatedAt: time.Now(),
+	}
+	if h.logFailedSubmissions {
+		queueable = true
+		sub.From = msg.From
+		sub.ToAddrs = msg.To
+		sub.ReplyTo = msg.ReplyTo
+		sub.Subject = msg.Subject
+		sub.BodyText = msg.BodyText
+		sub.BodyHTML = msg.BodyHTML
+		sub.Fields = msg.Fields
+		for _, a := range msg.Attachments {
+			sub.Attachments = append(sub.Attachments, storage.Attachment{
+				Filename: a.Filename, ContentType: a.ContentType, Data: a.Data,
+			})
+		}
+		if !h.cfg.StripClientIP {
+			sub.ClientIP = ratelimit.ClientIP(r, h.trustedProxies)
+		}
+	}
+	if err := g.Store().RecordSubmission(sub); err != nil {
+		g.ReportError(err)
+		return false, false
+	}
+	return true, queueable
+}
+
+// storableFields is the raw-fields column content (FR77): the submitted
+// form minus structural token fields, with the honeypot value redacted
+// (same posture as the failure log).
+func storableFields(form map[string][]string, honeypot string) map[string][]string {
+	out := redactedForm(form, honeypot)
+	for _, structural := range []string{csrf.TokenField, pobTokenField, turnstileField, toOverrideField} {
+		delete(out, structural)
+	}
+	return out
+}
+
 // writeSuccessResponse emits a 200 response. When `redirect_success` is
 // configured on the endpoint AND the request's Accept header prefers HTML
 // (browser form submit), Posthorn returns a 303 See Other to that URL
@@ -788,64 +1391,6 @@ func (h *Handler) authenticateAPIRequest(r *http.Request) (string, bool) {
 	return matched, matched != ""
 }
 
-// sendWithRetry implements the FR19-22 retry policy:
-//
-//   - On *transport.TransportError with class ErrTransient: wait 1s, retry once.
-//   - On *transport.TransportError with class ErrRateLimited: wait 5s, retry once.
-//   - On any class ErrTerminal (or non-TransportError): no retry.
-//   - The provided ctx carries the 10s request hard timeout (FR22);
-//     if it expires during the backoff, the second attempt is skipped.
-//
-// Returns the transport result and nil on success, or a zero result and the
-// most recent TransportError on failure.
-func sendWithRetry(ctx context.Context, t transport.Transport, msg transport.Message, logger *slog.Logger) (transport.SendResult, error) {
-	result, err := t.Send(ctx, msg)
-	if err == nil {
-		return result, nil
-	}
-
-	var te *transport.TransportError
-	if !errors.As(err, &te) {
-		// Non-TransportError — caller contract violation; treat as terminal.
-		return transport.SendResult{}, err
-	}
-
-	var delay time.Duration
-	switch te.Class {
-	case transport.ErrTransient:
-		delay = transientRetryDelay
-	case transport.ErrRateLimited:
-		delay = rateLimitedRetryDelay
-	default:
-		// ErrTerminal, ErrUnknown — no retry.
-		return transport.SendResult{}, err
-	}
-
-	logger.Info("send_retry_scheduled",
-		slog.String("class", te.Class.String()),
-		slog.Int("status", te.Status),
-		slog.Duration("delay", delay),
-	)
-
-	select {
-	case <-ctx.Done():
-		// Hit the 10s hard timeout before we could retry. Surface the
-		// original error.
-		return transport.SendResult{}, err
-	case <-time.After(delay):
-	}
-
-	retryResult, retryErr := t.Send(ctx, msg)
-	if retryErr == nil {
-		logger.Info("send_retry_succeeded")
-		return retryResult, nil
-	}
-	logger.Info("send_retry_failed",
-		slog.String("error", retryErr.Error()),
-	)
-	return transport.SendResult{}, retryErr
-}
-
 // redactedForm returns a copy of the form with the honeypot field
 // redacted so terminal-failure logs don't immortalize spam payloads
 // in operator logs. Non-honeypot fields pass through verbatim — the
@@ -902,6 +1447,46 @@ func isJSONContentType(ct string) bool {
 	return ct == "application/json"
 }
 
+// clientVisibleError marks a body-parse error whose message is authored
+// by this package (an API-shape violation like a nested object) and is
+// safe and useful to echo to the authenticated API caller. Raw decoder
+// errors from the stdlib are NOT wrapped in this type and stay
+// server-side — the client gets a generic 400 (#42).
+type clientVisibleError struct{ msg string }
+
+func (e *clientVisibleError) Error() string { return e.msg }
+
+// parseFormBody parses the request body for form-mode. multipart/form-data
+// goes through ParseMultipartForm — plain ParseForm silently ignores
+// multipart bodies (their fields never reached the pipeline before
+// v2.0; found and fixed during Story 17.1). The 4MB threshold is the
+// in-memory limit before file parts spill to disk; the request body as
+// a whole is already bounded by MaxBytesReader.
+func (h *Handler) parseFormBody(r *http.Request) error {
+	ct, _, _ := mime.ParseMediaType(r.Header.Get("Content-Type"))
+	if ct == "multipart/form-data" {
+		return r.ParseMultipartForm(4 << 20)
+	}
+	return r.ParseForm()
+}
+
+// vetAttachments enforces the endpoint's attachment policy and writes
+// the 422 response on violation (FR91). Returns ok=false when a
+// response was written.
+func (h *Handler) vetAttachments(w http.ResponseWriter, r *http.Request, candidates []transport.Attachment) ([]transport.Attachment, bool) {
+	accepted, violations := h.attachPolicy.vet(candidates)
+	if len(violations) == 0 {
+		return accepted, true
+	}
+	fieldErrors := make(map[string]string, len(violations))
+	for _, v := range violations {
+		fieldErrors[v.Name] = v.Reason
+	}
+	h.recorder.ValidationFailed(h.cfg.Path)
+	h.writeValidationErrorResponse(w, r, response.Validation(nil, fieldErrors))
+	return nil, false
+}
+
 // parseJSONBody decodes a JSON object request body into a url.Values map,
 // matching the shape produced by r.ParseForm so the downstream validation,
 // templating, and transport pipeline can be ingress-agnostic (FR36, FR38,
@@ -918,17 +1503,34 @@ func isJSONContentType(ct string) bool {
 //     form-mode multi-value fields like `name=a&name=b`).
 //   - Nested objects, top-level non-object bodies, and arrays containing
 //     non-primitives are rejected with a clear error (HTTP 400 via caller).
-func parseJSONBody(body io.Reader) (url.Values, error) {
+//
+// The "attachments" key is structural as of v2.0 (FR90): an array of
+// {filename, content_type, data} objects returned separately, never a
+// template field. Endpoints without the attachments opt-in reject
+// requests carrying it (422, in the caller).
+func parseJSONBody(body io.Reader) (url.Values, []apiAttachment, error) {
 	raw := make(map[string]any)
 	dec := json.NewDecoder(body)
 	if err := dec.Decode(&raw); err != nil {
-		return nil, err
+		return nil, nil, err
 	}
 	// Reject trailing content after the top-level object — e.g. `{"a":1}{"b":2}`
 	// or `{}garbage`. dec.More() reports whether the decoder has more JSON
 	// values to consume from the stream.
 	if dec.More() {
-		return nil, errors.New("unexpected trailing content after top-level JSON object")
+		return nil, nil, &clientVisibleError{"unexpected trailing content after top-level JSON object"}
+	}
+
+	var attachments []apiAttachment
+	if rawAtt, present := raw[attachmentsField]; present {
+		delete(raw, attachmentsField)
+		reencoded, err := json.Marshal(rawAtt)
+		if err != nil {
+			return nil, nil, &clientVisibleError{"attachments: unencodable value"}
+		}
+		if err := json.Unmarshal(reencoded, &attachments); err != nil {
+			return nil, nil, &clientVisibleError{`attachments: must be an array of {"filename", "content_type", "data"} objects`}
+		}
 	}
 
 	out := make(url.Values, len(raw))
@@ -945,16 +1547,16 @@ func parseJSONBody(body io.Reader) (url.Values, error) {
 		case []any:
 			strs, err := coerceJSONArray(k, val)
 			if err != nil {
-				return nil, err
+				return nil, nil, err
 			}
 			out[k] = strs
 		case map[string]any:
-			return nil, fmt.Errorf("nested objects are not supported in v1.1 (field %q is an object)", k)
+			return nil, nil, &clientVisibleError{fmt.Sprintf("nested objects are not supported in v1.1 (field %q is an object)", k)}
 		default:
-			return nil, fmt.Errorf("unsupported JSON type for field %q: %T", k, v)
+			return nil, nil, &clientVisibleError{fmt.Sprintf("unsupported JSON type for field %q: %T", k, v)}
 		}
 	}
-	return out, nil
+	return out, attachments, nil
 }
 
 // coerceJSONArray handles []any values from json.Unmarshal — converts
@@ -973,7 +1575,7 @@ func coerceJSONArray(field string, arr []any) ([]string, error) {
 		case float64:
 			out = append(out, formatJSONNumber(val))
 		default:
-			return nil, fmt.Errorf("field %q[%d]: nested arrays and objects are not supported in v1.1", field, i)
+			return nil, &clientVisibleError{fmt.Sprintf("field %q[%d]: nested arrays and objects are not supported in v1.1", field, i)}
 		}
 	}
 	return out, nil
diff --git a/core/go.mod b/core/go.mod
index 7e29b12..5b4a2bd 100644
--- a/core/go.mod
+++ b/core/go.mod
@@ -6,4 +6,16 @@ require (
 	github.com/BurntSushi/toml v1.6.0
 	github.com/google/uuid v1.6.0
 	github.com/hashicorp/golang-lru/v2 v2.0.7
+	modernc.org/sqlite v1.59.0
+)
+
+require (
+	github.com/dustin/go-humanize v1.0.1 // indirect
+	github.com/mattn/go-isatty v0.0.24 // indirect
+	github.com/ncruces/go-strftime v1.0.0 // indirect
+	github.com/remyoudompheng/bigfft v0.0.0-20230129092748-24d4a6f8daec // indirect
+	golang.org/x/sys v0.47.0 // indirect
+	modernc.org/libc v1.75.7 // indirect
+	modernc.org/mathutil v1.7.1 // indirect
+	modernc.org/memory v1.12.1 // indirect
 )
diff --git a/core/go.sum b/core/go.sum
index 57cc8d3..d3e2b38 100644
--- a/core/go.sum
+++ b/core/go.sum
@@ -1,6 +1,52 @@
 github.com/BurntSushi/toml v1.6.0 h1:dRaEfpa2VI55EwlIW72hMRHdWouJeRF7TPYhI+AUQjk=
 github.com/BurntSushi/toml v1.6.0/go.mod h1:ukJfTF/6rtPPRCnwkur4qwRxa8vTRFBF0uk2lLoLwho=
+github.com/dustin/go-humanize v1.0.1 h1:GzkhY7T5VNhEkwH0PVJgjz+fX1rhBrR7pRT3mDkpeCY=
+github.com/dustin/go-humanize v1.0.1/go.mod h1:Mu1zIs6XwVuF/gI1OepvI0qD18qycQx+mFykh5fBlto=
+github.com/google/pprof v0.0.0-20260802141513-ef3492d7dac3 h1:LMLX+LgTNWpfvCBdFebv6EsYotImrt/Ppc5cXIriCSo=
+github.com/google/pprof v0.0.0-20260802141513-ef3492d7dac3/go.mod h1:jl5iWTm0/hd5PjEYEOuwAJ57L/CibdZfrqZ5XA5GrCk=
 github.com/google/uuid v1.6.0 h1:NIvaJDMOsjHA8n1jAhLSgzrAzy1Hgr+hNrb57e+94F0=
 github.com/google/uuid v1.6.0/go.mod h1:TIyPZe4MgqvfeYDBFedMoGGpEw/LqOeaOT+nhxU+yHo=
 github.com/hashicorp/golang-lru/v2 v2.0.7 h1:a+bsQ5rvGLjzHuww6tVxozPZFVghXaHOwFs4luLUK2k=
 github.com/hashicorp/golang-lru/v2 v2.0.7/go.mod h1:QeFd9opnmA6QUJc5vARoKUSoFhyfM2/ZepoAG6RGpeM=
+github.com/mattn/go-isatty v0.0.24 h1:tGZZoVgT/KiqK1c8ocVLeDS8BSWMRd47J3Lbz7vsReI=
+github.com/mattn/go-isatty v0.0.24/go.mod h1:nMCL3Zebbrt45jsMDgnfIwz6ydEQApk5oEI3HqDio6A=
+github.com/ncruces/go-strftime v1.0.0 h1:HMFp8mLCTPp341M/ZnA4qaf7ZlsbTc+miZjCLOFAw7w=
+github.com/ncruces/go-strftime v1.0.0/go.mod h1:Fwc5htZGVVkseilnfgOVb9mKy6w1naJmn9CehxcKcls=
+github.com/remyoudompheng/bigfft v0.0.0-20230129092748-24d4a6f8daec h1:W09IVJc94icq4NjY3clb7Lk8O1qJ8BdBEF8z0ibU0rE=
+github.com/remyoudompheng/bigfft v0.0.0-20230129092748-24d4a6f8daec/go.mod h1:qqbHyh8v60DhA7CoWK5oRCqLrMHRGoxYCSS9EjAz6Eo=
+golang.org/x/mod v0.38.0 h1:MECBjubtXD7yj4HrhIUcywNaGeNVUdfVnxmPajOk4yk=
+golang.org/x/mod v0.38.0/go.mod h1:V6Xz0pq8TQ3dGqVQ1FVHuelZpAL0uNhSkk9ogYP3c40=
+golang.org/x/sync v0.22.0 h1:SZjpbeLmrCk4xhRSZFNZW5gFUeCeFgjekvI/+gfScek=
+golang.org/x/sync v0.22.0/go.mod h1:9xrNwdLfx4jkKbNva9FpL6vEN7evnE43NNNJQ2LF3+0=
+golang.org/x/sys v0.47.0 h1:o7XGOvZQCADBQQ4Y7VNq2dRWQR7JmOUW8Kxx4ZsNgWs=
+golang.org/x/sys v0.47.0/go.mod h1:4GL1E5IUh+htKOUEOaiffhrAeqysfVGipDYzABqnCmw=
+golang.org/x/tools v0.48.0 h1:3+hClM1aLL5mjMKm5ovokw9epgRXPuu2tILgismM6RE=
+golang.org/x/tools v0.48.0/go.mod h1:08xX0orndb/F7jJxGDicx061tyd5pcMto75YMAXr6lk=
+modernc.org/cc/v4 v4.29.2 h1:h6+9ciCnPKutf4I03CvheAvDLX7+IHlqR6Iy6J+cgd8=
+modernc.org/cc/v4 v4.29.2/go.mod h1:OnovgIhbbMXMu1aISnJ0wvVD1KnW+cAUJkIrAWh+kVI=
+modernc.org/ccgo/v4 v4.35.0 h1:F+TUsmw09QxLzmi3aeYYGxjAXarmZaKgj3mKQHNaA8w=
+modernc.org/ccgo/v4 v4.35.0/go.mod h1:qrVGs9S3Sr2Ztcg9ve+kTAYMp5a3YvWjo+SoN06kJ5I=
+modernc.org/fileutil v1.4.0 h1:j6ZzNTftVS054gi281TyLjHPp6CPHr2KCxEXjEbD6SM=
+modernc.org/fileutil v1.4.0/go.mod h1:EqdKFDxiByqxLk8ozOxObDSfcVOv/54xDs/DUHdvCUU=
+modernc.org/gc/v2 v2.6.5 h1:nyqdV8q46KvTpZlsw66kWqwXRHdjIlJOhG6kxiV/9xI=
+modernc.org/gc/v2 v2.6.5/go.mod h1:YgIahr1ypgfe7chRuJi2gD7DBQiKSLMPgBQe9oIiito=
+modernc.org/gc/v3 v3.1.5 h1:21ldfPfRYE31Tb7B3mwAK8gy1AxP4+dKjrOQPfqakoc=
+modernc.org/gc/v3 v3.1.5/go.mod h1:HFK/6AGESC7Ex+EZJhJ2Gni6cTaYpSMmU/cT9RmlfYY=
+modernc.org/goabi0 v0.2.0 h1:HvEowk7LxcPd0eq6mVOAEMai46V+i7Jrj13t4AzuNks=
+modernc.org/goabi0 v0.2.0/go.mod h1:CEFRnnJhKvWT1c1JTI3Avm+tgOWbkOu5oPA8eH8LnMI=
+modernc.org/libc v1.75.7 h1:o3DTP9/0p9pKmY2WCKQaySW6wIiZhNM7wc2lUoyhfew=
+modernc.org/libc v1.75.7/go.mod h1:bO5o2ztHxBb2rjz0PgdHN0sSMw57CgxGFLZ3Qd/QpVQ=
+modernc.org/mathutil v1.7.1 h1:GCZVGXdaN8gTqB1Mf/usp1Y/hSqgI2vAGGP4jZMCxOU=
+modernc.org/mathutil v1.7.1/go.mod h1:4p5IwJITfppl0G4sUEDtCr4DthTaT47/N3aT6MhfgJg=
+modernc.org/memory v1.12.1 h1:nFMiWrpStgZczNl6XI9GnIk/rWhYIyHGUaR04pGbp9g=
+modernc.org/memory v1.12.1/go.mod h1:/JP4VbVC+K5sU2wZi9bHoq2MAkCnrt2r98UGeSK7Mjw=
+modernc.org/opt v0.2.0 h1:tGyef5ApycA7FSEOMraay9SaTk5zmbx7Tu+cJs4QKZg=
+modernc.org/opt v0.2.0/go.mod h1:03fq9lsNfvkYSfxrfUhZCWPk1lm4cq4N+Bh//bEtgns=
+modernc.org/sortutil v1.2.1 h1:+xyoGf15mM3NMlPDnFqrteY07klSFxLElE2PVuWIJ7w=
+modernc.org/sortutil v1.2.1/go.mod h1:7ZI3a3REbai7gzCLcotuw9AC4VZVpYMjDzETGsSMqJE=
+modernc.org/sqlite v1.59.0 h1:X1es1GpqBlS/5T+vbM4HLUdaa8OtQx468DF2vrx+38A=
+modernc.org/sqlite v1.59.0/go.mod h1:+paeT2A3iPRHkQDwG7oA6Tk0zQd5woMEI8q7orfry8k=
+modernc.org/strutil v1.2.1 h1:UneZBkQA+DX2Rp35KcM69cSsNES9ly8mQWD71HKlOA0=
+modernc.org/strutil v1.2.1/go.mod h1:EHkiggD70koQxjVdSBM3JKM7k6L0FbGE5eymy9i3B9A=
+modernc.org/token v1.1.0 h1:Xl7Ap9dKaEs5kLoOQeQmPWevfnk/DM5qcLcYlA8ys6Y=
+modernc.org/token v1.1.0/go.mod h1:UGzOrNV1mAFSEB63lOFHIpNRUVMvYTc6yu1SMY/XTDM=
diff --git a/core/idempotency/durable.go b/core/idempotency/durable.go
new file mode 100644
index 0000000..e4b8e2c
--- /dev/null
+++ b/core/idempotency/durable.go
@@ -0,0 +1,134 @@
+package idempotency
+
+import (
+	"sync"
+	"time"
+
+	"github.com/craigmccaskill/posthorn/storage"
+)
+
+// Cacher is the idempotency contract the gateway consumes. Two
+// implementations: the v1.x in-memory Cache (ADR-8) and the
+// storage-backed Durable (FR81). The gateway swaps between them at
+// construction based on whether [storage] is configured — the exact
+// backend-swap seam ADR-8 reserved.
+type Cacher interface {
+	Lookup(key string) (resp *Response, inFlight bool)
+	ClaimInFlight(key string) bool
+	Store(key string, resp Response)
+	Abandon(key string)
+}
+
+var (
+	_ Cacher = (*Cache)(nil)
+	_ Cacher = (*Durable)(nil)
+)
+
+// Durable is the SQLite-backed idempotency cache (FR81): same contract
+// as Cache, restart-survivable entries, same 24h TTL, expiry enforced
+// on read with background pruning.
+//
+// The in-flight tracker stays in-memory: ADR-9's 409 semantics are
+// process-local, which NFR26's single-writer stance makes correct by
+// assumption. Only completed responses persist.
+//
+// Degrade posture (NFR27): while the storage gate is unhealthy, lookups
+// miss and stores drop — callers fall through to a fresh send. A
+// retried key during a disk outage may therefore double-send; that is
+// the documented cost of never letting storage block mail.
+type Durable struct {
+	gate     *storage.Gate
+	endpoint string
+	ttl      time.Duration
+
+	mu       sync.Mutex
+	inflight map[string]struct{}
+
+	// now is injectable for TTL tests. Production: time.Now.
+	now func() time.Time
+}
+
+// NewDurable constructs the storage-backed cache for one endpoint
+// (per-endpoint scoping preserved via the endpoint column — FR41's
+// no-cross-endpoint-collision guarantee, now by key, not by instance).
+func NewDurable(gate *storage.Gate, endpoint string, ttl time.Duration) *Durable {
+	if ttl <= 0 {
+		ttl = DefaultTTL
+	}
+	return &Durable{
+		gate:     gate,
+		endpoint: endpoint,
+		ttl:      ttl,
+		inflight: make(map[string]struct{}),
+		now:      time.Now,
+	}
+}
+
+// Lookup implements Cacher. Same three-shape contract as Cache.Lookup.
+func (d *Durable) Lookup(key string) (*Response, bool) {
+	d.mu.Lock()
+	_, inflight := d.inflight[key]
+	d.mu.Unlock()
+	if inflight {
+		return nil, true
+	}
+	if !d.gate.Healthy() {
+		return nil, false
+	}
+	status, contentType, body, ok, err := d.gate.Store().GetIdempotent(key, d.endpoint, d.now())
+	if err != nil {
+		d.gate.ReportError(err)
+		return nil, false
+	}
+	if !ok {
+		return nil, false
+	}
+	return &Response{Status: status, Body: body, ContentType: contentType}, false
+}
+
+// ClaimInFlight implements Cacher. Process-local (ADR-9, NFR26).
+func (d *Durable) ClaimInFlight(key string) bool {
+	// A completed entry must refuse the claim so the caller re-Lookups,
+	// mirroring Cache.ClaimInFlight.
+	if resp, _ := d.lookupStored(key); resp != nil {
+		return false
+	}
+	d.mu.Lock()
+	defer d.mu.Unlock()
+	if _, ok := d.inflight[key]; ok {
+		return false
+	}
+	d.inflight[key] = struct{}{}
+	return true
+}
+
+func (d *Durable) lookupStored(key string) (*Response, bool) {
+	if !d.gate.Healthy() {
+		return nil, false
+	}
+	status, contentType, body, ok, err := d.gate.Store().GetIdempotent(key, d.endpoint, d.now())
+	if err != nil || !ok {
+		return nil, false
+	}
+	return &Response{Status: status, Body: body, ContentType: contentType}, false
+}
+
+// Store implements Cacher: persist and release the claim.
+func (d *Durable) Store(key string, resp Response) {
+	if d.gate.Healthy() {
+		err := d.gate.Store().PutIdempotent(key, d.endpoint, resp.Status, resp.ContentType, resp.Body, d.now().Add(d.ttl))
+		if err != nil {
+			d.gate.ReportError(err)
+		}
+	}
+	d.mu.Lock()
+	delete(d.inflight, key)
+	d.mu.Unlock()
+}
+
+// Abandon implements Cacher: release the claim without persisting.
+func (d *Durable) Abandon(key string) {
+	d.mu.Lock()
+	delete(d.inflight, key)
+	d.mu.Unlock()
+}
diff --git a/core/lifecycle/forward.go b/core/lifecycle/forward.go
new file mode 100644
index 0000000..1f30c93
--- /dev/null
+++ b/core/lifecycle/forward.go
@@ -0,0 +1,202 @@
+package lifecycle
+
+import (
+	"bytes"
+	"context"
+	"crypto/hmac"
+	"crypto/sha256"
+	"encoding/hex"
+	"fmt"
+	"log/slog"
+	"net/http"
+	"time"
+
+	"github.com/craigmccaskill/posthorn/storage"
+)
+
+// SignatureHeader carries the HMAC-SHA256 of the request body under the
+// endpoint's webhook_secret, hex-encoded with a scheme prefix:
+// "sha256=<hex>". Receivers recompute and constant-time compare (FR84).
+const SignatureHeader = "X-Posthorn-Signature"
+
+// forwardTimeout bounds one delivery attempt. Callback receivers are
+// operator-controlled servers; 5s matches the transport-side posture.
+const forwardTimeout = 5 * time.Second
+
+// Webhook is one endpoint's callback target (from config).
+type Webhook struct {
+	URL    string
+	Secret string
+}
+
+// Sign returns the SignatureHeader value for body under secret.
+func Sign(body []byte, secret string) string {
+	mac := hmac.New(sha256.New, []byte(secret))
+	mac.Write(body)
+	return "sha256=" + hex.EncodeToString(mac.Sum(nil))
+}
+
+// ForwardHooks observe delivery outcomes for metrics. outcome is a
+// fixed enum: "sent", "queued", "dropped".
+type ForwardHooks func(endpoint, outcome string)
+
+// Forwarder delivers normalized events to per-endpoint webhooks:
+// inline first, riding the storage forward-queue on transient failure
+// (FR84, same sync-first posture as mail).
+type Forwarder struct {
+	Webhooks map[string]Webhook // endpoint path → target
+	Gate     *storage.Gate
+	Logger   *slog.Logger
+	OnResult ForwardHooks // nil-safe
+
+	// Client is injectable for tests. Nil means a 5s-timeout default.
+	Client *http.Client
+
+	// Now is injectable for tests. Nil means time.Now.
+	Now func() time.Time
+}
+
+func (f *Forwarder) client() *http.Client {
+	if f.Client != nil {
+		return f.Client
+	}
+	return &http.Client{Timeout: forwardTimeout}
+}
+
+func (f *Forwarder) now() time.Time {
+	if f.Now != nil {
+		return f.Now()
+	}
+	return time.Now()
+}
+
+func (f *Forwarder) result(endpoint, outcome string) {
+	if f.OnResult != nil {
+		f.OnResult(endpoint, outcome)
+	}
+}
+
+// Deliver attempts one inline delivery for endpoint; transient failures
+// enqueue for background retry. A no-webhook endpoint is a silent no-op
+// (the caller filters, but defense in depth).
+func (f *Forwarder) Deliver(ctx context.Context, endpoint string, payload []byte) {
+	wh, ok := f.Webhooks[endpoint]
+	if !ok {
+		return
+	}
+	logger := f.Logger.With(slog.String("endpoint", endpoint))
+
+	retryable, err := f.attempt(ctx, wh, payload)
+	if err == nil {
+		logger.Info("lifecycle_forward_sent")
+		f.result(endpoint, "sent")
+		return
+	}
+	if retryable && f.Gate.Healthy() {
+		if qerr := f.Gate.Store().EnqueueForward(endpoint, payload, f.now()); qerr != nil {
+			f.Gate.ReportError(qerr)
+		} else {
+			logger.Warn("lifecycle_forward_queued", slog.String("error", err.Error()))
+			f.result(endpoint, "queued")
+			return
+		}
+	}
+	logger.Error("lifecycle_forward_dropped", slog.String("error", err.Error()))
+	f.result(endpoint, "dropped")
+}
+
+// attempt POSTs payload to the webhook. Classification mirrors FR19-22:
+// 2xx success; 429/5xx/network retryable; other 4xx terminal.
+//
+// NFR29: wh.Secret is used for signing only; it must never reach a log
+// or an error value.
+func (f *Forwarder) attempt(ctx context.Context, wh Webhook, payload []byte) (retryable bool, err error) {
+	ctx, cancel := context.WithTimeout(ctx, forwardTimeout)
+	defer cancel()
+	req, err := http.NewRequestWithContext(ctx, http.MethodPost, wh.URL, bytes.NewReader(payload))
+	if err != nil {
+		return false, err
+	}
+	req.Header.Set("Content-Type", "application/json")
+	req.Header.Set(SignatureHeader, Sign(payload, wh.Secret))
+
+	resp, err := f.client().Do(req)
+	if err != nil {
+		return true, err
+	}
+	defer func() { _ = resp.Body.Close() }()
+	switch {
+	case resp.StatusCode >= 200 && resp.StatusCode < 300:
+		return false, nil
+	case resp.StatusCode == http.StatusTooManyRequests, resp.StatusCode >= 500:
+		return true, statusError(resp.StatusCode)
+	default:
+		return false, statusError(resp.StatusCode)
+	}
+}
+
+func statusError(code int) error {
+	return fmt.Errorf("webhook receiver returned status %d", code)
+}
+
+// RunQueue drains the forward queue until ctx is canceled — the
+// lifecycle counterpart of the mail retry worker, same jittered-poll
+// shape, one goroutine (NFR26).
+func (f *Forwarder) RunQueue(ctx context.Context, interval time.Duration) {
+	if interval <= 0 {
+		interval = 30 * time.Second
+	}
+	for {
+		select {
+		case <-ctx.Done():
+			return
+		case <-time.After(interval):
+		}
+		f.ProcessDue(ctx)
+	}
+}
+
+// ProcessDue performs one poll of the forward queue. Exposed for
+// deterministic tests.
+func (f *Forwarder) ProcessDue(ctx context.Context) {
+	if !f.Gate.Healthy() {
+		return
+	}
+	due, err := f.Gate.Store().ClaimDueForwards(f.now(), 10)
+	if err != nil {
+		f.Logger.Error("lifecycle_queue_claim_failed", slog.String("error", err.Error()))
+		return
+	}
+	for _, p := range due {
+		if ctx.Err() != nil {
+			return
+		}
+		logger := f.Logger.With(slog.String("endpoint", p.Endpoint), slog.Int("attempt", p.Attempt))
+		wh, ok := f.Webhooks[p.Endpoint]
+		if !ok {
+			// Endpoint's webhook removed between restarts: drop.
+			_, _ = f.Gate.Store().RecordForwardOutcome(p.ID, false, f.now())
+			logger.Warn("lifecycle_forward_dropped", slog.String("error", "webhook no longer configured"))
+			f.result(p.Endpoint, "dropped")
+			continue
+		}
+		retryable, err := f.attempt(ctx, wh, p.Payload)
+		if err == nil {
+			_, _ = f.Gate.Store().RecordForwardOutcome(p.ID, false, f.now())
+			logger.Info("lifecycle_forward_sent")
+			f.result(p.Endpoint, "sent")
+			continue
+		}
+		dropped, oerr := f.Gate.Store().RecordForwardOutcome(p.ID, retryable, f.now())
+		if oerr != nil {
+			f.Gate.ReportError(oerr)
+			continue
+		}
+		if dropped || !retryable {
+			logger.Error("lifecycle_forward_dropped", slog.String("error", err.Error()))
+			f.result(p.Endpoint, "dropped")
+		} else {
+			logger.Warn("lifecycle_forward_retry_scheduled", slog.String("error", err.Error()))
+		}
+	}
+}
diff --git a/core/lifecycle/handler.go b/core/lifecycle/handler.go
new file mode 100644
index 0000000..6754f1d
--- /dev/null
+++ b/core/lifecycle/handler.go
@@ -0,0 +1,171 @@
+package lifecycle
+
+import (
+	"crypto/subtle"
+	"encoding/json"
+	"io"
+	"log/slog"
+	"net"
+	"net/http"
+	"time"
+
+	"github.com/craigmccaskill/posthorn/metrics"
+	"github.com/craigmccaskill/posthorn/ratelimit"
+	"github.com/craigmccaskill/posthorn/storage"
+)
+
+// maxEventBody bounds an inbound event payload. Postmark events are
+// single-digit KB; 256KB is generous headroom, not an invitation.
+const maxEventBody = 256 << 10
+
+// Threat posture for the ingestion endpoint (threat→defense table,
+// architecture doc): forged events poisoning the suppression list are
+// blocked by mandatory fail-closed basic auth; retry storms and
+// brute-force are blunted by the per-IP rate limit; oversized bodies by
+// MaxBytesReader; unknown message IDs are answered 200 so a
+// misconfigured (or probing) sender gets no retry loop and no oracle.
+type Handler struct {
+	username  string
+	password  string
+	gate      *storage.Gate
+	forwarder *Forwarder
+	logger    *slog.Logger
+	recorder  *metrics.Recorder
+	limiter   *ratelimit.Limiter
+
+	// now is injectable for tests. Production: time.Now.
+	now func() time.Time
+}
+
+// NewHandler builds the /events/postmark handler (FR82). username and
+// password are the mandatory basic-auth pair; forwarder carries the
+// per-endpoint webhook map and may deliver inline or via the queue.
+func NewHandler(username, password string, gate *storage.Gate, forwarder *Forwarder, logger *slog.Logger, recorder *metrics.Recorder) (*Handler, error) {
+	// 60 posts/min per source IP: far above any legitimate Postmark
+	// event rate for a self-hosted sender, low enough to blunt
+	// brute-force against the basic-auth pair.
+	limiter, err := ratelimit.New(60, time.Minute, 0)
+	if err != nil {
+		return nil, err
+	}
+	return &Handler{
+		username:  username,
+		password:  password,
+		gate:      gate,
+		forwarder: forwarder,
+		logger:    logger,
+		recorder:  recorder,
+		limiter:   limiter,
+		now:       time.Now,
+	}, nil
+}
+
+// ServeHTTP implements the Postmark event sink (FR82, FR83, FR85).
+func (h *Handler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
+	if r.Method != http.MethodPost {
+		w.Header().Set("Allow", http.MethodPost)
+		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
+		return
+	}
+
+	ip := remoteIP(r)
+	if !h.limiter.Allow(ip) {
+		http.Error(w, "rate limit exceeded", http.StatusTooManyRequests)
+		return
+	}
+
+	// Fail-closed basic auth, constant-time on both fields (NFR29).
+	user, pass, ok := r.BasicAuth()
+	userOK := subtle.ConstantTimeCompare([]byte(user), []byte(h.username))
+	passOK := subtle.ConstantTimeCompare([]byte(pass), []byte(h.password))
+	if !ok || userOK&passOK != 1 {
+		w.Header().Set("WWW-Authenticate", `Basic realm="posthorn-events"`)
+		http.Error(w, "unauthorized", http.StatusUnauthorized)
+		return
+	}
+
+	body, err := io.ReadAll(http.MaxBytesReader(w, r.Body, maxEventBody))
+	if err != nil {
+		http.Error(w, "request body too large", http.StatusRequestEntityTooLarge)
+		return
+	}
+
+	// From here on the answer is 200 regardless of processing outcome:
+	// the sender is authenticated, and non-2xx answers only buy
+	// provider retry storms for events we will never process
+	// differently (FR83). Problems surface in logs and metrics.
+	w.WriteHeader(http.StatusOK)
+	_, _ = w.Write([]byte("ok"))
+
+	ev, messageID, err := NormalizePostmark(body, h.now())
+	if err != nil {
+		h.logger.Warn("lifecycle_event_malformed", slog.String("error", err.Error()))
+		h.recorder.LifecycleDropped("malformed")
+		return
+	}
+
+	if !h.gate.Healthy() {
+		// Degraded storage: no correlation possible. Drop loudly.
+		h.logger.Warn("lifecycle_event_dropped_storage_degraded", slog.String("event", ev.Event))
+		h.recorder.LifecycleDropped("unmatched")
+		return
+	}
+	sub, found, err := h.gate.Store().FindByMessageID(messageID)
+	if err != nil {
+		h.gate.ReportError(err)
+		h.recorder.LifecycleDropped("unmatched")
+		return
+	}
+	if !found {
+		h.logger.Info("lifecycle_event_unmatched",
+			slog.String("event", ev.Event),
+			slog.String("transport_message_id", messageID),
+		)
+		h.recorder.LifecycleDropped("unmatched")
+		return
+	}
+
+	ev.SubmissionID = sub.ID
+	ev.Endpoint = sub.Endpoint
+	h.recorder.LifecycleEvent(ev.Event)
+	h.logger.Info("lifecycle_event",
+		slog.String("event", ev.Event),
+		slog.String("submission_id", sub.ID),
+		slog.String("endpoint", sub.Endpoint),
+	)
+
+	// FR85: hard bounces and spam complaints auto-suppress globally.
+	if (ev.Event == EventHardBounce || ev.Event == EventSpamComplaint) && ev.Recipient != "" {
+		if err := h.gate.Store().AddSuppression(ev.Recipient, suppressionReason(ev.Event), sub.Endpoint, h.now()); err != nil {
+			h.gate.ReportError(err)
+		} else {
+			h.logger.Info("suppression_added",
+				slog.String("reason", suppressionReason(ev.Event)),
+				slog.String("endpoint", sub.Endpoint),
+			)
+		}
+	}
+
+	// FR84: forward to the originating endpoint's webhook, if any.
+	payload, err := json.Marshal(ev)
+	if err != nil {
+		h.logger.Error("lifecycle_event_encode_failed", slog.String("error", err.Error()))
+		return
+	}
+	h.forwarder.Deliver(r.Context(), sub.Endpoint, payload)
+}
+
+func suppressionReason(event string) string {
+	if event == EventSpamComplaint {
+		return storage.ReasonSpamComplaint
+	}
+	return storage.ReasonHardBounce
+}
+
+func remoteIP(r *http.Request) string {
+	host, _, err := net.SplitHostPort(r.RemoteAddr)
+	if err != nil {
+		return r.RemoteAddr
+	}
+	return host
+}
diff --git a/core/lifecycle/lifecycle.go b/core/lifecycle/lifecycle.go
new file mode 100644
index 0000000..acfe625
--- /dev/null
+++ b/core/lifecycle/lifecycle.go
@@ -0,0 +1,148 @@
+// Package lifecycle ingests provider delivery events and forwards them
+// to the originating caller (FR82-FR85, ADR-22).
+//
+// v2.0 speaks one provider dialect — Postmark — behind a
+// provider-agnostic normalized event shape. The normalized fields are
+// the forward contract; the raw provider payload rides along as
+// explicitly best-effort provider_data. Additional providers slot in as
+// new normalizers behind the same shape.
+package lifecycle
+
+import (
+	"encoding/json"
+	"fmt"
+	"time"
+)
+
+// Event kinds (FR83). Label-safe operator-facing enum (NFR30) — never
+// derived from payload content outside this fixed set.
+const (
+	EventDelivered     = "delivered"
+	EventHardBounce    = "hard_bounce"
+	EventSoftBounce    = "soft_bounce"
+	EventSpamComplaint = "spam_complaint"
+	EventOpened        = "opened"
+	EventClicked       = "clicked"
+	EventOther         = "other"
+)
+
+// Event is the normalized shape (FR83) — both what Posthorn forwards to
+// webhook_url and the only contract consumers should couple to.
+type Event struct {
+	// Event is one of the Event* constants.
+	Event string `json:"event"`
+
+	// SubmissionID is Posthorn's submission UUID, correlated from the
+	// provider message ID via the submission log. The stable join key
+	// for callers who recorded submission IDs at send time.
+	SubmissionID string `json:"submission_id"`
+
+	// Endpoint is the originating endpoint path ("/contact",
+	// "smtp_listener").
+	Endpoint string `json:"endpoint"`
+
+	// Recipient is the affected address, when the provider names one.
+	Recipient string `json:"recipient,omitempty"`
+
+	// Timestamp is the provider's event time, best-effort; ingestion
+	// time when the provider omits or mangles it.
+	Timestamp time.Time `json:"timestamp"`
+
+	// Provider names the source dialect ("postmark").
+	Provider string `json:"provider"`
+
+	// ProviderData is the raw provider payload, passed through
+	// best-effort. Consumers coupling to it are on their own (ADR-22);
+	// the normalized fields above are the API.
+	ProviderData json.RawMessage `json:"provider_data,omitempty"`
+}
+
+// postmarkEvent captures the fields Posthorn reads from Postmark's
+// webhook payloads. Postmark spreads the recipient and timestamp across
+// differently-named fields per RecordType; all candidates are listed
+// and coalesced.
+type postmarkEvent struct {
+	RecordType string `json:"RecordType"`
+	Type       string `json:"Type"` // bounce subtype (HardBounce, SoftBounce, Transient, ...)
+	MessageID  string `json:"MessageID"`
+
+	Email     string `json:"Email"`     // Bounce, SpamComplaint
+	Recipient string `json:"Recipient"` // Delivery, Open, Click
+
+	DeliveredAt string `json:"DeliveredAt"`
+	BouncedAt   string `json:"BouncedAt"`
+	ReceivedAt  string `json:"ReceivedAt"`
+}
+
+// hardBounceTypes are the Postmark bounce subtypes that indicate the
+// mailbox is durably undeliverable — the FR85 auto-suppress set.
+// Everything else bounce-shaped (SoftBounce, Transient, DnsError, ...)
+// normalizes to soft_bounce and does not suppress.
+var hardBounceTypes = map[string]bool{
+	"HardBounce":          true,
+	"BadEmailAddress":     true,
+	"ManuallyDeactivated": true,
+}
+
+// NormalizePostmark parses a Postmark webhook body into the normalized
+// shape (FR83). The provider MessageID is returned separately for
+// submission-log correlation. Unknown RecordTypes normalize to "other"
+// rather than erroring — Postmark adding event types must not break
+// ingestion.
+func NormalizePostmark(body []byte, now time.Time) (ev Event, messageID string, err error) {
+	var pe postmarkEvent
+	if err := json.Unmarshal(body, &pe); err != nil {
+		return Event{}, "", fmt.Errorf("lifecycle: parse postmark payload: %w", err)
+	}
+	if pe.RecordType == "" {
+		return Event{}, "", fmt.Errorf("lifecycle: postmark payload has no RecordType")
+	}
+
+	kind := EventOther
+	recipient := pe.Recipient
+	ts := pe.ReceivedAt
+	switch pe.RecordType {
+	case "Delivery":
+		kind = EventDelivered
+		ts = firstNonEmpty(pe.DeliveredAt, ts)
+	case "Bounce":
+		kind = EventSoftBounce
+		if hardBounceTypes[pe.Type] {
+			kind = EventHardBounce
+		}
+		recipient = firstNonEmpty(pe.Email, recipient)
+		ts = firstNonEmpty(pe.BouncedAt, ts)
+	case "SpamComplaint":
+		kind = EventSpamComplaint
+		recipient = firstNonEmpty(pe.Email, recipient)
+		ts = firstNonEmpty(pe.BouncedAt, ts)
+	case "Open":
+		kind = EventOpened
+	case "Click":
+		kind = EventClicked
+	}
+
+	when := now
+	if ts != "" {
+		if parsed, perr := time.Parse(time.RFC3339, ts); perr == nil {
+			when = parsed
+		}
+	}
+
+	return Event{
+		Event:        kind,
+		Recipient:    recipient,
+		Timestamp:    when.UTC(),
+		Provider:     "postmark",
+		ProviderData: json.RawMessage(body),
+	}, pe.MessageID, nil
+}
+
+func firstNonEmpty(vals ...string) string {
+	for _, v := range vals {
+		if v != "" {
+			return v
+		}
+	}
+	return ""
+}
diff --git a/core/metrics/handlers.go b/core/metrics/handlers.go
index bb6f981..34796bd 100644
--- a/core/metrics/handlers.go
+++ b/core/metrics/handlers.go
@@ -9,10 +9,38 @@ import (
 // rate-limit-free; operators concerned about exposure firewall the path
 // at the reverse proxy (FR54).
 func HealthzHandler() http.Handler {
+	return HealthzHandlerWithStorage(nil)
+}
+
+// StorageState reports the storage layer's current health for /healthz
+// (FR80). Wired by cmd/posthorn when a [storage] block is configured.
+type StorageState func() (healthy bool)
+
+// HealthzHandlerWithStorage extends /healthz with the storage canary
+// state. With a nil state func the response is the v1.x plain-text "ok",
+// byte-identical. With storage configured the body becomes JSON:
+//
+//	{"status":"ok","storage":"ok"}      — canary passing
+//	{"status":"ok","storage":"degraded"} — canary failing
+//
+// The HTTP status stays 200 in both cases: a degraded disk does not
+// stop mail flow (NFR27), so it must not fail liveness probes and cause
+// restarts that wouldn't help.
+func HealthzHandlerWithStorage(state StorageState) http.Handler {
 	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
-		w.Header().Set("Content-Type", "text/plain; charset=utf-8")
+		if state == nil {
+			w.Header().Set("Content-Type", "text/plain; charset=utf-8")
+			w.WriteHeader(http.StatusOK)
+			_, _ = w.Write([]byte("ok"))
+			return
+		}
+		storage := "ok"
+		if !state() {
+			storage = "degraded"
+		}
+		w.Header().Set("Content-Type", "application/json")
 		w.WriteHeader(http.StatusOK)
-		_, _ = w.Write([]byte("ok"))
+		_, _ = w.Write([]byte(`{"status":"ok","storage":"` + storage + `"}`))
 	})
 }
 
diff --git a/core/metrics/metrics.go b/core/metrics/metrics.go
index 8f9fd28..2b6a088 100644
--- a/core/metrics/metrics.go
+++ b/core/metrics/metrics.go
@@ -158,6 +158,73 @@ func (c *Counter) Emit(w io.Writer) error {
 	return nil
 }
 
+// --- Gauge -------------------------------------------------------------
+
+// Gauge is a set-to-current-value metric (may go up or down), added in
+// v2.0 for the storage surface (FR80): posthorn_storage_healthy and
+// posthorn_retry_queue_depth. Same label-series model as Counter.
+type Gauge struct {
+	name       string
+	help       string
+	labelNames []string
+
+	mu     sync.Mutex
+	values map[string]float64
+}
+
+// NewGauge constructs a gauge. Same contract as NewCounter.
+func NewGauge(name, help string, labelNames []string) *Gauge {
+	return &Gauge{
+		name:       name,
+		help:       help,
+		labelNames: append([]string(nil), labelNames...),
+		values:     make(map[string]float64),
+	}
+}
+
+// Name returns the gauge's name (collector contract).
+func (g *Gauge) Name() string { return g.name }
+
+// Set sets the gauge for the given label values.
+func (g *Gauge) Set(v float64, labelValues ...string) {
+	if len(labelValues) != len(g.labelNames) {
+		panic(fmt.Sprintf("metrics.Gauge %s: got %d label values, want %d", g.name, len(labelValues), len(g.labelNames)))
+	}
+	key := encodeLabelValues(labelValues)
+	g.mu.Lock()
+	g.values[key] = v
+	g.mu.Unlock()
+}
+
+// Emit emits the gauge's exposition lines (collector contract).
+func (g *Gauge) Emit(w io.Writer) error {
+	g.mu.Lock()
+	keys := make([]string, 0, len(g.values))
+	for k := range g.values {
+		keys = append(keys, k)
+	}
+	snapshot := make(map[string]float64, len(g.values))
+	for _, k := range keys {
+		snapshot[k] = g.values[k]
+	}
+	g.mu.Unlock()
+
+	sort.Strings(keys)
+	if _, err := fmt.Fprintf(w, "# HELP %s %s\n", g.name, escapeHelp(g.help)); err != nil {
+		return err
+	}
+	if _, err := fmt.Fprintf(w, "# TYPE %s gauge\n", g.name); err != nil {
+		return err
+	}
+	for _, k := range keys {
+		labelStr := renderLabels(g.labelNames, k)
+		if _, err := fmt.Fprintf(w, "%s%s %g\n", g.name, labelStr, snapshot[k]); err != nil {
+			return err
+		}
+	}
+	return nil
+}
+
 // --- Histogram ---------------------------------------------------------
 
 // Histogram observes numeric values into a fixed set of buckets. Each
diff --git a/core/metrics/recorder.go b/core/metrics/recorder.go
index 4d93cd0..3be62ff 100644
--- a/core/metrics/recorder.go
+++ b/core/metrics/recorder.go
@@ -18,15 +18,31 @@ var LatencyBuckets = []float64{0.001, 0.005, 0.01, 0.05, 0.1, 0.5, 1, 5, 10}
 // without an enabling-condition check; tests that don't care about
 // metrics pass nil.
 type Recorder struct {
-	submitted      *Counter
-	sent           *Counter
-	failed         *Counter
-	rateLimited    *Counter
-	authFailed     *Counter
-	spamBlocked    *Counter
+	submitted        *Counter
+	sent             *Counter
+	failed           *Counter
+	rateLimited      *Counter
+	authFailed       *Counter
+	spamBlocked      *Counter
+	checkFailedOpen  *Counter
 	validationFailed *Counter
 	idempotentReplay *Counter
-	sendLatency    *Histogram
+	sendLatency      *Histogram
+
+	// v2.0 storage surface (FR78, FR80).
+	queued          *Counter
+	queueSent       *Counter
+	queueRetried    *Counter
+	queueDeadLetter *Counter
+	storageHealthy  *Gauge
+	retryQueueDepth *Gauge
+
+	// v2.0 lifecycle + suppression surface (FR82-FR86). Label values
+	// are fixed enums / endpoint paths only (NFR30).
+	suppressed        *Counter
+	lifecycleEvents   *Counter
+	lifecycleDropped  *Counter
+	lifecycleForwards *Counter
 }
 
 // NewRecorder constructs a Recorder backed by counters and histograms
@@ -60,9 +76,14 @@ func NewRecorder(reg *Registry) *Recorder {
 		),
 		spamBlocked: NewCounter(
 			"posthorn_spam_blocked_total",
-			"Form-mode submissions silent-rejected by spam defenses (honeypot, origin).",
+			"Form-mode submissions rejected by spam defenses (honeypot/origin silent-200; csrf/reputation 403).",
 			[]string{"endpoint", "kind"},
 		),
+		checkFailedOpen: NewCounter(
+			"posthorn_check_failed_open_total",
+			"Spam checks whose provider errored and were allowed through (fail-open). A rising rate is a silent-bypass window. check is \"reputation\" or \"captcha\".",
+			[]string{"endpoint", "check"},
+		),
 		validationFailed: NewCounter(
 			"posthorn_validation_failed_total",
 			"Submissions rejected with HTTP 422 for missing required fields or malformed email.",
@@ -79,6 +100,56 @@ func NewRecorder(reg *Registry) *Recorder {
 			LatencyBuckets,
 			[]string{"endpoint", "transport"},
 		),
+		queued: NewCounter(
+			"posthorn_submissions_queued_total",
+			"Submissions whose inline retries exhausted transiently and entered the background retry queue (202 to api-mode callers).",
+			[]string{"endpoint", "transport"},
+		),
+		queueSent: NewCounter(
+			"posthorn_queue_sent_total",
+			"Queued submissions delivered by a background retry.",
+			[]string{"endpoint"},
+		),
+		queueRetried: NewCounter(
+			"posthorn_queue_retries_total",
+			"Background retry attempts that failed transiently and rescheduled.",
+			[]string{"endpoint"},
+		),
+		queueDeadLetter: NewCounter(
+			"posthorn_queue_dead_lettered_total",
+			"Queued submissions abandoned as failed (terminal error or attempts exhausted).",
+			[]string{"endpoint"},
+		),
+		storageHealthy: NewGauge(
+			"posthorn_storage_healthy",
+			"1 when the storage canary write succeeds, 0 while degraded (mail still flows synchronously; nothing persists).",
+			nil,
+		),
+		retryQueueDepth: NewGauge(
+			"posthorn_retry_queue_depth",
+			"Submissions currently waiting in (or claimed from) the retry queue.",
+			nil,
+		),
+		suppressed: NewCounter(
+			"posthorn_suppressed_recipients_total",
+			"Recipients removed from sends by the suppression list (FR86).",
+			[]string{"endpoint"},
+		),
+		lifecycleEvents: NewCounter(
+			"posthorn_lifecycle_events_total",
+			"Provider lifecycle events accepted and normalized. event is the fixed normalized enum.",
+			[]string{"event"},
+		),
+		lifecycleDropped: NewCounter(
+			"posthorn_lifecycle_dropped_total",
+			"Inbound lifecycle posts dropped without processing. reason is \"unmatched\" (no submission for the message ID) or \"malformed\".",
+			[]string{"reason"},
+		),
+		lifecycleForwards: NewCounter(
+			"posthorn_lifecycle_forwards_total",
+			"Callback forwarding outcomes per originating endpoint. outcome is \"sent\", \"queued\", or \"dropped\".",
+			[]string{"endpoint", "outcome"},
+		),
 	}
 	reg.Register(r.submitted)
 	reg.Register(r.sent)
@@ -86,9 +157,20 @@ func NewRecorder(reg *Registry) *Recorder {
 	reg.Register(r.rateLimited)
 	reg.Register(r.authFailed)
 	reg.Register(r.spamBlocked)
+	reg.Register(r.checkFailedOpen)
 	reg.Register(r.validationFailed)
 	reg.Register(r.idempotentReplay)
 	reg.Register(r.sendLatency)
+	reg.Register(r.queued)
+	reg.Register(r.queueSent)
+	reg.Register(r.queueRetried)
+	reg.Register(r.queueDeadLetter)
+	reg.Register(r.storageHealthy)
+	reg.Register(r.retryQueueDepth)
+	reg.Register(r.suppressed)
+	reg.Register(r.lifecycleEvents)
+	reg.Register(r.lifecycleDropped)
+	reg.Register(r.lifecycleForwards)
 	return r
 }
 
@@ -137,8 +219,9 @@ func (r *Recorder) AuthFailed(endpoint string) {
 	r.authFailed.Inc(endpoint)
 }
 
-// SpamBlocked records a silent-200 spam rejection (honeypot or origin
-// check). kind is "honeypot" or "origin".
+// SpamBlocked records a spam-check rejection. kind is "honeypot",
+// "origin", "csrf", or "reputation" — an operator-facing enum, never
+// submitter content (NFR24).
 func (r *Recorder) SpamBlocked(endpoint, kind string) {
 	if r == nil {
 		return
@@ -146,6 +229,17 @@ func (r *Recorder) SpamBlocked(endpoint, kind string) {
 	r.spamBlocked.Inc(endpoint, kind)
 }
 
+// CheckFailedOpen records a spam check whose provider errored and was
+// allowed through (fail-open) — a silent-bypass signal. check is the
+// operator-facing check name ("reputation", "captcha"), never submitter
+// content (NFR24).
+func (r *Recorder) CheckFailedOpen(endpoint, check string) {
+	if r == nil {
+		return
+	}
+	r.checkFailedOpen.Inc(endpoint, check)
+}
+
 // ValidationFailed records a 422 response for required-fields or
 // email-format failure.
 func (r *Recorder) ValidationFailed(endpoint string) {
@@ -162,3 +256,93 @@ func (r *Recorder) IdempotentReplay(endpoint string) {
 	}
 	r.idempotentReplay.Inc(endpoint)
 }
+
+// Queued records a submission entering the background retry queue after
+// exhausting inline retries (FR78).
+func (r *Recorder) Queued(endpoint, transport string) {
+	if r == nil {
+		return
+	}
+	r.queued.Inc(endpoint, transport)
+}
+
+// QueueSent records a background retry that delivered.
+func (r *Recorder) QueueSent(endpoint string) {
+	if r == nil {
+		return
+	}
+	r.queueSent.Inc(endpoint)
+}
+
+// QueueRetried records a background retry that failed transiently and
+// rescheduled.
+func (r *Recorder) QueueRetried(endpoint string) {
+	if r == nil {
+		return
+	}
+	r.queueRetried.Inc(endpoint)
+}
+
+// QueueDeadLettered records a queued submission abandoned as failed.
+func (r *Recorder) QueueDeadLettered(endpoint string) {
+	if r == nil {
+		return
+	}
+	r.queueDeadLetter.Inc(endpoint)
+}
+
+// SetStorageHealthy flips the FR80 canary gauge.
+func (r *Recorder) SetStorageHealthy(healthy bool) {
+	if r == nil {
+		return
+	}
+	v := 0.0
+	if healthy {
+		v = 1
+	}
+	r.storageHealthy.Set(v)
+}
+
+// SetQueueDepth publishes the current retry-queue depth.
+func (r *Recorder) SetQueueDepth(n int) {
+	if r == nil {
+		return
+	}
+	r.retryQueueDepth.Set(float64(n))
+}
+
+// Suppressed records recipients removed from a send by the suppression
+// list (FR86). n is the number of removed recipients.
+func (r *Recorder) Suppressed(endpoint string, n int) {
+	if r == nil || n <= 0 {
+		return
+	}
+	r.suppressed.Add(int64(n), endpoint)
+}
+
+// LifecycleEvent records one accepted, normalized provider event. kind
+// must be a lifecycle.Event* enum value (NFR30).
+func (r *Recorder) LifecycleEvent(kind string) {
+	if r == nil {
+		return
+	}
+	r.lifecycleEvents.Inc(kind)
+}
+
+// LifecycleDropped records an inbound event post dropped without
+// processing. reason is "unmatched" or "malformed".
+func (r *Recorder) LifecycleDropped(reason string) {
+	if r == nil {
+		return
+	}
+	r.lifecycleDropped.Inc(reason)
+}
+
+// LifecycleForward records a callback delivery outcome ("sent",
+// "queued", "dropped").
+func (r *Recorder) LifecycleForward(endpoint, outcome string) {
+	if r == nil {
+		return
+	}
+	r.lifecycleForwards.Inc(endpoint, outcome)
+}
diff --git a/core/reputation/reputation.go b/core/reputation/reputation.go
new file mode 100644
index 0000000..830b4cf
--- /dev/null
+++ b/core/reputation/reputation.go
@@ -0,0 +1,172 @@
+// Package reputation checks a submitter's email and IP against a
+// reputation provider (StopForumSpam) so form-mode endpoints can reject
+// known form-spam identities. It targets the observed spam pattern:
+// distributed reply-bait from burner addresses, where the content varies
+// by language and shape but the sender identity and source IP are what
+// repeats and what public databases already catalog.
+//
+// The check is content-agnostic (it never looks at the message), caches
+// results in a bounded LRU, and fails open by default — a provider
+// outage must never block legitimate mail.
+package reputation
+
+import (
+	"context"
+	"encoding/json"
+	"fmt"
+	"net/http"
+	"net/url"
+	"time"
+
+	lru "github.com/hashicorp/golang-lru/v2"
+)
+
+// defaultBaseURL is StopForumSpam's public lookup API. No key required.
+const defaultBaseURL = "https://api.stopforumspam.org/api"
+
+// Config configures a Checker. Zero values get sensible defaults in New.
+type Config struct {
+	BaseURL    string        // "" → StopForumSpam public API
+	CheckEmail bool          // look up the submitter email
+	CheckIP    bool          // look up the client IP
+	Threshold  float64       // block when a looked-up field's confidence ≥ this (0–100)
+	FailOpen   bool          // provider error → allow (true) or block (false)
+	Timeout    time.Duration // per-lookup HTTP timeout
+	CacheSize  int           // LRU capacity
+	CacheTTL   time.Duration // how long a lookup result is reused
+}
+
+// Checker performs cached reputation lookups.
+type Checker struct {
+	baseURL    string
+	checkEmail bool
+	checkIP    bool
+	threshold  float64
+	failOpen   bool
+	http       *http.Client
+	cache      *lru.Cache[string, cachedResult]
+	ttl        time.Duration
+	now        func() time.Time
+}
+
+// Result is the outcome of a reputation check.
+type Result struct {
+	Blocked bool
+	Reason  string // operator-facing detail; never contains submitter content beyond the matched field
+	// FailedOpen is true when a provider error was suppressed (FailOpen).
+	// The handler meters this so a sustained outage's silent-bypass
+	// window is visible.
+	FailedOpen bool
+}
+
+type cachedResult struct {
+	result  Result
+	expires time.Time
+}
+
+// New builds a Checker from cfg.
+func New(cfg Config) (*Checker, error) {
+	if !cfg.CheckEmail && !cfg.CheckIP {
+		return nil, fmt.Errorf("reputation: at least one of email/ip must be checked")
+	}
+	base := cfg.BaseURL
+	if base == "" {
+		base = defaultBaseURL
+	}
+	size := cfg.CacheSize
+	if size <= 0 {
+		size = 10000
+	}
+	cache, err := lru.New[string, cachedResult](size)
+	if err != nil {
+		return nil, fmt.Errorf("reputation: cache: %w", err)
+	}
+	timeout := cfg.Timeout
+	if timeout <= 0 {
+		timeout = 2 * time.Second
+	}
+	ttl := cfg.CacheTTL
+	if ttl <= 0 {
+		ttl = time.Hour
+	}
+	return &Checker{
+		baseURL:    base,
+		checkEmail: cfg.CheckEmail,
+		checkIP:    cfg.CheckIP,
+		threshold:  cfg.Threshold,
+		failOpen:   cfg.FailOpen,
+		http:       &http.Client{Timeout: timeout},
+		cache:      cache,
+		ttl:        ttl,
+		now:        time.Now,
+	}, nil
+}
+
+// sfsResponse is the subset of the StopForumSpam JSON we read.
+type sfsResponse struct {
+	Success int      `json:"success"`
+	Email   sfsField `json:"email"`
+	IP      sfsField `json:"ip"`
+}
+
+type sfsField struct {
+	Appears    int     `json:"appears"`
+	Confidence float64 `json:"confidence"`
+}
+
+// Check looks up email and/or ip and returns whether the submission
+// should be blocked. Cached results are reused within the TTL. On a
+// provider or decode error the result honors FailOpen.
+func (c *Checker) Check(ctx context.Context, email, ip string) Result {
+	key := email + "|" + ip
+	if cr, ok := c.cache.Get(key); ok && c.now().Before(cr.expires) {
+		return cr.result
+	}
+
+	res, err := c.lookup(ctx, email, ip)
+	if err != nil {
+		if c.failOpen {
+			return Result{Blocked: false, FailedOpen: true, Reason: err.Error()}
+		}
+		return Result{Blocked: true, Reason: "reputation provider error (fail-closed): " + err.Error()}
+	}
+
+	c.cache.Add(key, cachedResult{result: res, expires: c.now().Add(c.ttl)})
+	return res
+}
+
+func (c *Checker) lookup(ctx context.Context, email, ip string) (Result, error) {
+	q := url.Values{"json": {""}}
+	if c.checkEmail && email != "" {
+		q.Set("email", email)
+	}
+	if c.checkIP && ip != "" {
+		q.Set("ip", ip)
+	}
+
+	req, err := http.NewRequestWithContext(ctx, http.MethodGet, c.baseURL+"?"+q.Encode(), nil)
+	if err != nil {
+		return Result{}, fmt.Errorf("build request: %w", err)
+	}
+	resp, err := c.http.Do(req)
+	if err != nil {
+		return Result{}, fmt.Errorf("provider request: %w", err)
+	}
+	defer func() { _ = resp.Body.Close() }()
+	if resp.StatusCode != http.StatusOK {
+		return Result{}, fmt.Errorf("provider status %d", resp.StatusCode)
+	}
+
+	var sr sfsResponse
+	if err := json.NewDecoder(resp.Body).Decode(&sr); err != nil {
+		return Result{}, fmt.Errorf("decode response: %w", err)
+	}
+
+	if c.checkEmail && email != "" && sr.Email.Appears == 1 && sr.Email.Confidence >= c.threshold {
+		return Result{Blocked: true, Reason: fmt.Sprintf("email reputation confidence %.0f ≥ %.0f", sr.Email.Confidence, c.threshold)}, nil
+	}
+	if c.checkIP && ip != "" && sr.IP.Appears == 1 && sr.IP.Confidence >= c.threshold {
+		return Result{Blocked: true, Reason: fmt.Sprintf("ip reputation confidence %.0f ≥ %.0f", sr.IP.Confidence, c.threshold)}, nil
+	}
+	return Result{Blocked: false}, nil
+}
diff --git a/core/response/response.go b/core/response/response.go
index 8037403..97175d9 100644
--- a/core/response/response.go
+++ b/core/response/response.go
@@ -36,6 +36,15 @@ type Error struct {
 type Success struct {
 	Status       string `json:"status"`
 	SubmissionID string `json:"submission_id"`
+
+	// Suppressed lists recipients removed from this send by the
+	// suppression list, keyed by address with the suppression reason as
+	// the value (FR86, v2.0). Empty on sends with no suppressed
+	// recipients — including every send on a storage-less deployment —
+	// so v1.x response bodies are byte-identical. When Status is
+	// "suppressed", every recipient was on the list and nothing was
+	// sent; 2xx still means terminally handled — do not retry.
+	Suppressed map[string]string `json:"suppressed,omitempty"`
 }
 
 // DryRun is the JSON envelope returned on 200 when the endpoint has
@@ -43,8 +52,8 @@ type Success struct {
 // passed to transport.Send so operators can debug template rendering
 // and recipient resolution without sending mail.
 type DryRun struct {
-	Status          string         `json:"status"`
-	SubmissionID    string         `json:"submission_id"`
+	Status          string          `json:"status"`
+	SubmissionID    string          `json:"submission_id"`
 	PreparedMessage PreparedMessage `json:"prepared_message"`
 }
 
@@ -57,6 +66,7 @@ type PreparedMessage struct {
 	ReplyTo  string   `json:"reply_to,omitempty"`
 	Subject  string   `json:"subject"`
 	BodyText string   `json:"body_text"`
+	BodyHTML string   `json:"body_html,omitempty"`
 }
 
 // WriteJSON writes body as JSON with the given status code.
diff --git a/core/smtp/config.go b/core/smtp/config.go
index e739530..62894ac 100644
--- a/core/smtp/config.go
+++ b/core/smtp/config.go
@@ -35,9 +35,10 @@ const (
 	// allowlist + recipient cap remain in force as the only gates.
 	// Only safe when the listener is bound to a private network
 	// (Docker bridge, loopback) where network access already implies
-	// trust. The validator refuses to combine AuthNone with a public
-	// bind address only by convention — exposing a bare-listener
-	// publicly is the operator's responsibility to avoid.
+	// trust. The config-package validator refuses AuthNone on a bind
+	// address it cannot verify as private unless the operator sets
+	// trusted_network = true (#41) — enforced at parse time, so both
+	// `posthorn validate` and `serve` catch it.
 	AuthNone AuthMode = "none"
 )
 
@@ -100,11 +101,35 @@ type ListenerConfig struct {
 	// IdleTimeout closes a connection idle this long. Default 60s.
 	IdleTimeout config.Duration `toml:"idle_timeout"`
 
+	// MaxConnections caps concurrent connections across all clients;
+	// MaxConnectionsPerIP caps them per remote IP (#50). 0 = defaults
+	// via the Effective helpers. Excess connections get 421 and close.
+	MaxConnections      int `toml:"max_connections"`
+	MaxConnectionsPerIP int `toml:"max_connections_per_ip"`
+
 	// Transport is the outbound transport block — same shape as
 	// [endpoints.transport] (FR68).
 	Transport config.TransportConfig `toml:"transport"`
 }
 
+// EffectiveMaxConnections resolves the global concurrent-connection cap
+// (default 100).
+func (c *ListenerConfig) EffectiveMaxConnections() int {
+	if c.MaxConnections <= 0 {
+		return 100
+	}
+	return c.MaxConnections
+}
+
+// EffectiveMaxConnectionsPerIP resolves the per-IP concurrent-connection
+// cap (default 16).
+func (c *ListenerConfig) EffectiveMaxConnectionsPerIP() int {
+	if c.MaxConnectionsPerIP <= 0 {
+		return 16
+	}
+	return c.MaxConnectionsPerIP
+}
+
 // Validate runs parse-time checks on the listener config. Returns the
 // first error so operators see actionable feedback. Order: listen,
 // allowed_senders (most fundamental), auth shape, TLS shape, then
diff --git a/core/smtp/listener.go b/core/smtp/listener.go
index 84013f2..c78fba5 100644
--- a/core/smtp/listener.go
+++ b/core/smtp/listener.go
@@ -14,9 +14,20 @@ import (
 
 	"github.com/craigmccaskill/posthorn/log"
 	"github.com/craigmccaskill/posthorn/metrics"
+	"github.com/craigmccaskill/posthorn/ratelimit"
+	"github.com/craigmccaskill/posthorn/storage"
 	"github.com/craigmccaskill/posthorn/transport"
 )
 
+// AUTH brute-force budget — token bucket per remote IP, mirroring the
+// HTTP api-mode defense (gateway's defaultAuthFailureBudget). Each
+// failed AUTH consumes a token; an exhausted bucket gets 421 and the
+// connection closes. Vars (not consts) so tests can override; #50.
+var (
+	authFailureBudget   = 10
+	authFailureInterval = time.Minute
+)
+
 // Listener is the inbound SMTP ingress. Owns a TCP listener and a
 // goroutine per accepted connection. Implements ingress.Ingress.
 type Listener struct {
@@ -26,11 +37,21 @@ type Listener struct {
 	tlsConfig *tls.Config // nil when RequireTLS is false and no client-cert
 	logger    *slog.Logger
 	recorder  *metrics.Recorder
+	gate      *storage.Gate // nil = no [storage]; v1.x behavior (FR77)
 
 	mu       sync.Mutex
 	listener net.Listener
 	stopped  chan struct{}
 	wg       sync.WaitGroup
+
+	// authFail is the per-IP AUTH brute-force limiter (#50). Never nil.
+	authFail *ratelimit.Limiter
+
+	// Connection accounting (#50): global + per-IP concurrent caps,
+	// enforced in the accept loop before a session goroutine spawns.
+	connMu      sync.Mutex
+	activeConns int
+	perIPConns  map[string]int
 }
 
 // New constructs a Listener from a validated config and a transport
@@ -38,6 +59,13 @@ type Listener struct {
 // can't be loaded. maxBodySize is the parsed byte count from
 // ListenerConfig.MaxMessageSize (caller parses; this package treats
 // it opaquely).
+// AttachStorage wires the optional storage gate (FR76/FR77). Called by
+// cmd/posthorn when a [storage] block is configured. Nil-safe: without
+// it the listener is v1.x.
+func (l *Listener) AttachStorage(gate *storage.Gate) {
+	l.gate = gate
+}
+
 func New(cfg ListenerConfig, tp transport.Transport, maxBodySize int64, logger *slog.Logger, recorder *metrics.Recorder) (*Listener, error) {
 	if logger == nil {
 		logger = log.Discard()
@@ -46,17 +74,67 @@ func New(cfg ListenerConfig, tp transport.Transport, maxBodySize int64, logger *
 	if err != nil {
 		return nil, err
 	}
+	authFail, err := ratelimit.New(authFailureBudget, authFailureInterval, 0)
+	if err != nil {
+		return nil, fmt.Errorf("smtp_listener: auth-failure limiter: %w", err)
+	}
 	return &Listener{
-		cfg:       cfg,
-		transport: tp,
-		maxBody:   maxBodySize,
-		tlsConfig: tlsCfg,
-		logger:    logger,
-		recorder:  recorder,
-		stopped:   make(chan struct{}),
+		cfg:        cfg,
+		transport:  tp,
+		maxBody:    maxBodySize,
+		tlsConfig:  tlsCfg,
+		logger:     logger,
+		recorder:   recorder,
+		stopped:    make(chan struct{}),
+		authFail:   authFail,
+		perIPConns: make(map[string]int),
 	}, nil
 }
 
+// acquireConnSlot reserves a connection slot for remoteIP, enforcing
+// the global and per-IP caps. Returns false when either cap is hit.
+func (l *Listener) acquireConnSlot(remoteIP string) bool {
+	l.connMu.Lock()
+	defer l.connMu.Unlock()
+	if l.activeConns >= l.cfg.EffectiveMaxConnections() {
+		return false
+	}
+	if l.perIPConns[remoteIP] >= l.cfg.EffectiveMaxConnectionsPerIP() {
+		return false
+	}
+	l.activeConns++
+	l.perIPConns[remoteIP]++
+	return true
+}
+
+// releaseConnSlot returns a slot reserved by acquireConnSlot.
+func (l *Listener) releaseConnSlot(remoteIP string) {
+	l.connMu.Lock()
+	defer l.connMu.Unlock()
+	l.activeConns--
+	if n := l.perIPConns[remoteIP] - 1; n > 0 {
+		l.perIPConns[remoteIP] = n
+	} else {
+		delete(l.perIPConns, remoteIP)
+	}
+}
+
+// authFailureExceeded records one AUTH failure for remoteIP and reports
+// whether the budget is now exhausted (#50). Successful auths never
+// consume budget — mirrors the HTTP api-mode brute-force defense.
+func (l *Listener) authFailureExceeded(remoteIP string) bool {
+	return !l.authFail.Allow(remoteIP)
+}
+
+// remoteIPOf extracts the host part of a connection's remote address.
+func remoteIPOf(conn net.Conn) string {
+	host, _, err := net.SplitHostPort(conn.RemoteAddr().String())
+	if err != nil {
+		return conn.RemoteAddr().String()
+	}
+	return host
+}
+
 // buildTLSConfig assembles the *tls.Config used for STARTTLS and (if
 // configured) client-cert verification. Returns nil when no TLS is
 // needed (RequireTLS false AND no client-cert auth).
@@ -159,6 +237,25 @@ func (l *Listener) Stop(ctx context.Context) error {
 // machine. Closes the connection on return.
 func (l *Listener) handleConnection(conn net.Conn) {
 	defer func() { _ = conn.Close() }()
+
+	// #50: enforce the global and per-IP concurrent-connection caps
+	// before any protocol work. Refused connections get a one-line 421
+	// so well-behaved clients back off and retry.
+	remoteIP := remoteIPOf(conn)
+	if !l.acquireConnSlot(remoteIP) {
+		// Bound the refusal write: a zero-window client under exactly the
+		// flood this cap defends against must not block this goroutine
+		// (it is counted in l.wg, so a hang would stall Stop's drain).
+		_ = conn.SetWriteDeadline(time.Now().Add(5 * time.Second))
+		_, _ = conn.Write([]byte("421 4.7.0 Too many connections, try again later\r\n"))
+		l.logger.Info("smtp_connection_refused",
+			slog.String("remote_ip", remoteIP),
+			slog.String("reason", "connection_cap"),
+		)
+		return
+	}
+	defer l.releaseConnSlot(remoteIP)
+
 	sess := newSession(conn, l)
 	sess.run()
 }
diff --git a/core/smtp/parse.go b/core/smtp/parse.go
index 20a1d88..09caffe 100644
--- a/core/smtp/parse.go
+++ b/core/smtp/parse.go
@@ -2,13 +2,16 @@ package smtp
 
 import (
 	"bytes"
+	"encoding/base64"
 	"fmt"
 	"io"
 	"mime"
 	"mime/multipart"
+	"mime/quotedprintable"
 	"net/mail"
 	"strings"
 
+	"github.com/craigmccaskill/posthorn/template"
 	"github.com/craigmccaskill/posthorn/transport"
 )
 
@@ -29,8 +32,11 @@ import (
 //     CRLF in those values from constructing sibling headers in the
 //     outbound message.
 //
-//   - For multipart bodies we prefer the `text/plain` part; HTML-only
-//     bodies are rejected (v2 will add HTML support).
+//   - For multipart bodies, the first `text/plain` part becomes BodyText
+//     and the first `text/html` part becomes BodyHTML (FR75). HTML-only
+//     messages — previously rejected 554 in v1.x — are accepted, with
+//     BodyText auto-derived from the HTML so the outbound mail always
+//     carries a readable text part (FR72 reuse).
 func parseMIMEToMessage(data []byte, envelopeFrom string, envelopeRcpts []string) (transport.Message, error) {
 	m, err := mail.ReadMessage(bytes.NewReader(data))
 	if err != nil {
@@ -63,78 +69,115 @@ func parseMIMEToMessage(data []byte, envelopeFrom string, envelopeRcpts []string
 		replyTo = decoded
 	}
 
-	body, err := extractPlainTextBody(m)
+	bodyText, bodyHTML, err := extractBody(m)
 	if err != nil {
 		return transport.Message{}, err
 	}
+	if bodyText == "" && bodyHTML != "" {
+		// FR75: HTML-only inbound gets a derived text part so the
+		// outbound send is always well-formed multipart.
+		bodyText = template.HTMLToText(bodyHTML)
+	}
 
 	return transport.Message{
 		From:     fromHdr,
 		To:       append([]string(nil), envelopeRcpts...), // FR68/NFR22: envelope only
 		ReplyTo:  replyTo,
 		Subject:  subject,
-		BodyText: body,
+		BodyText: bodyText,
+		BodyHTML: bodyHTML,
 	}, nil
 }
 
-// extractPlainTextBody returns the text/plain content of a parsed MIME
-// message. For multipart messages, walks the parts and prefers
-// text/plain over text/html. HTML-only messages are rejected with a
-// clear error (HTML body support is v2 scope).
-func extractPlainTextBody(m *mail.Message) (string, error) {
+// decodeTransferEncoding wraps r so reads yield decoded content, based on
+// the part's Content-Transfer-Encoding header. quoted-printable and base64
+// are decoded; 7bit/8bit/binary and an absent header pass through
+// unwrapped, matching RFC 2045 default (7bit).
+func decodeTransferEncoding(cte string, r io.Reader) io.Reader {
+	switch strings.ToLower(strings.TrimSpace(cte)) {
+	case "quoted-printable":
+		return quotedprintable.NewReader(r)
+	case "base64":
+		return base64.NewDecoder(base64.StdEncoding, r)
+	default:
+		return r
+	}
+}
+
+// extractBody returns the text/plain and text/html content of a parsed
+// MIME message (FR75). For multipart messages, the first part of each
+// type wins. Single-part text/plain fills only text; single-part
+// text/html fills only html (the caller derives the text part). A
+// message with neither is an error.
+func extractBody(m *mail.Message) (text, html string, err error) {
 	contentType := m.Header.Get("Content-Type")
 	mediaType, params, err := mime.ParseMediaType(contentType)
 	if err != nil {
 		// No Content-Type → assume text/plain US-ASCII per RFC 822.
-		buf, err := io.ReadAll(m.Body)
-		if err != nil {
-			return "", fmt.Errorf("read body: %w", err)
+		buf, rerr := io.ReadAll(m.Body)
+		if rerr != nil {
+			return "", "", fmt.Errorf("read body: %w", rerr)
 		}
-		return string(buf), nil
+		return string(buf), "", nil
 	}
 
 	switch {
 	case mediaType == "" || strings.HasPrefix(mediaType, "text/plain"):
-		buf, err := io.ReadAll(m.Body)
-		if err != nil {
-			return "", fmt.Errorf("read body: %w", err)
+		buf, rerr := io.ReadAll(decodeTransferEncoding(m.Header.Get("Content-Transfer-Encoding"), m.Body))
+		if rerr != nil {
+			return "", "", fmt.Errorf("read body: %w", rerr)
 		}
-		return string(buf), nil
+		return string(buf), "", nil
 	case strings.HasPrefix(mediaType, "text/html"):
-		return "", fmt.Errorf("HTML-only message body not supported in v1.0; send multipart/alternative with a text/plain part")
+		buf, rerr := io.ReadAll(decodeTransferEncoding(m.Header.Get("Content-Transfer-Encoding"), m.Body))
+		if rerr != nil {
+			return "", "", fmt.Errorf("read body: %w", rerr)
+		}
+		return "", string(buf), nil
 	case strings.HasPrefix(mediaType, "multipart/"):
 		boundary := params["boundary"]
 		if boundary == "" {
-			return "", fmt.Errorf("multipart Content-Type missing boundary")
+			return "", "", fmt.Errorf("multipart Content-Type missing boundary")
 		}
-		return readPlainTextFromMultipart(m.Body, boundary)
+		return readPartsFromMultipart(m.Body, boundary)
 	default:
-		return "", fmt.Errorf("unsupported Content-Type: %s", mediaType)
+		return "", "", fmt.Errorf("unsupported Content-Type: %s", mediaType)
 	}
 }
 
-// readPlainTextFromMultipart walks the parts of a multipart body and
-// returns the first text/plain content found. Returns an error if no
-// text/plain part exists.
-func readPlainTextFromMultipart(body io.Reader, boundary string) (string, error) {
+// readPartsFromMultipart walks the parts of a multipart body and
+// captures the first text/plain and the first text/html content. At
+// least one of the two must exist.
+func readPartsFromMultipart(body io.Reader, boundary string) (text, html string, err error) {
 	mr := multipart.NewReader(body, boundary)
 	for {
-		part, err := mr.NextPart()
-		if err == io.EOF {
-			return "", fmt.Errorf("multipart message has no text/plain part")
+		part, perr := mr.NextPart()
+		if perr == io.EOF {
+			if text == "" && html == "" {
+				return "", "", fmt.Errorf("multipart message has no text/plain or text/html part")
+			}
+			return text, html, nil
 		}
-		if err != nil {
-			return "", fmt.Errorf("multipart read: %w", err)
+		if perr != nil {
+			return "", "", fmt.Errorf("multipart read: %w", perr)
 		}
 		ct := part.Header.Get("Content-Type")
 		mediaType, _, _ := mime.ParseMediaType(ct)
-		if mediaType == "" || strings.HasPrefix(mediaType, "text/plain") {
-			buf, err := io.ReadAll(part)
-			_ = part.Close()
-			if err != nil {
-				return "", fmt.Errorf("read text/plain part: %w", err)
+		switch {
+		case (mediaType == "" || strings.HasPrefix(mediaType, "text/plain")) && text == "":
+			buf, rerr := io.ReadAll(decodeTransferEncoding(part.Header.Get("Content-Transfer-Encoding"), part))
+			if rerr != nil {
+				_ = part.Close()
+				return "", "", fmt.Errorf("read text/plain part: %w", rerr)
+			}
+			text = string(buf)
+		case strings.HasPrefix(mediaType, "text/html") && html == "":
+			buf, rerr := io.ReadAll(decodeTransferEncoding(part.Header.Get("Content-Transfer-Encoding"), part))
+			if rerr != nil {
+				_ = part.Close()
+				return "", "", fmt.Errorf("read text/html part: %w", rerr)
 			}
-			return string(buf), nil
+			html = string(buf)
 		}
 		_ = part.Close()
 	}
diff --git a/core/smtp/session.go b/core/smtp/session.go
index 5de5cd6..9620d0d 100644
--- a/core/smtp/session.go
+++ b/core/smtp/session.go
@@ -6,6 +6,7 @@ import (
 	"crypto/subtle"
 	"crypto/tls"
 	"encoding/base64"
+	"errors"
 	"fmt"
 	"io"
 	"log/slog"
@@ -16,9 +17,16 @@ import (
 
 	uuid "github.com/google/uuid"
 
+	"github.com/craigmccaskill/posthorn/storage"
 	"github.com/craigmccaskill/posthorn/transport"
 )
 
+// sendTimeout is the hard upper bound on a single DATA submission's
+// outbound send, including any retries — the same FR22 bound the HTTP
+// gateway applies via its requestTimeout. Declared as a var so tests
+// can override; production never mutates it.
+var sendTimeout = 10 * time.Second
+
 // session is the per-connection SMTP state machine.
 //
 // State transitions (RFC 5321-shaped, simplified to what Posthorn needs):
@@ -33,16 +41,16 @@ import (
 // Invalid command sequences return 503 5.5.1 "Bad sequence of commands"
 // without leaving the current state.
 type session struct {
-	l       *Listener
-	conn    net.Conn
-	tp      *textproto.Conn
-	logger  *slog.Logger
-	id      string
+	l      *Listener
+	conn   net.Conn
+	tp     *textproto.Conn
+	logger *slog.Logger
+	id     string
 
 	// Negotiated state.
-	tlsActive       bool
-	authedUser      string // empty until auth completes
-	authedViaCert   bool
+	tlsActive     bool
+	authedUser    string // empty until auth completes
+	authedViaCert bool
 
 	// Per-transaction state. Resets on RSET, MAIL FROM, or after
 	// successful DATA.
@@ -97,7 +105,11 @@ func (s *session) run() {
 				continue
 			}
 		case "AUTH":
-			s.handleAUTH(arg)
+			if s.handleAUTH(arg) {
+				// Brute-force budget exhausted (#50); 421 already sent.
+				s.logger.Info("smtp_session_close", slog.String("reason", "auth_rate_limited"))
+				return
+			}
 		case "MAIL":
 			s.handleMAIL(arg)
 		case "RCPT":
@@ -217,20 +229,23 @@ func (s *session) handleSTARTTLS() bool {
 	return true
 }
 
-func (s *session) handleAUTH(arg string) {
+// handleAUTH processes an AUTH command. Returns true when the session
+// must close because the caller's AUTH-failure budget is exhausted
+// (#50) — the 421 reply has already been written.
+func (s *session) handleAUTH(arg string) (closeSession bool) {
 	if s.l.cfg.RequireTLS && !s.tlsActive {
 		_ = s.writeReply(530, "5.7.0 Must issue STARTTLS first")
-		return
+		return false
 	}
 	if !s.canAdvertiseAuth() {
 		_ = s.writeReply(502, "5.5.1 AUTH not supported")
-		return
+		return false
 	}
 	// Accept only AUTH PLAIN for v1.0.
 	const plainPrefix = "PLAIN"
 	if len(arg) < len(plainPrefix) || !strings.EqualFold(arg[:len(plainPrefix)], plainPrefix) {
 		_ = s.writeReply(504, "5.5.4 Auth mechanism not supported (PLAIN only)")
-		return
+		return false
 	}
 	credsB64 := strings.TrimSpace(arg[len(plainPrefix):])
 	if credsB64 == "" {
@@ -238,31 +253,47 @@ func (s *session) handleAUTH(arg string) {
 		// Next line should be the base64 credentials.
 		line, err := s.tp.ReadLine()
 		if err != nil {
-			return
+			return false
 		}
 		credsB64 = line
 	}
 	raw, err := base64.StdEncoding.DecodeString(credsB64)
 	if err != nil {
-		_ = s.writeReply(535, "5.7.8 Malformed AUTH credentials")
-		return
+		return s.authFailed("5.7.8 Malformed AUTH credentials", "")
 	}
 	// PLAIN format: \x00<user>\x00<pass>
 	parts := bytes.SplitN(raw, []byte{0}, 3)
 	if len(parts) != 3 {
-		_ = s.writeReply(535, "5.7.8 Malformed AUTH credentials")
-		return
+		return s.authFailed("5.7.8 Malformed AUTH credentials", "")
 	}
 	user := string(parts[1])
 	pass := string(parts[2])
 	if !s.verifyUser(user, pass) {
-		_ = s.writeReply(535, "5.7.8 Authentication failed")
-		s.logger.Info("smtp_auth_failed", slog.String("user", user))
-		return
+		return s.authFailed("5.7.8 Authentication failed", user)
 	}
 	s.authedUser = user
 	_ = s.writeReply(235, "2.7.0 Authentication successful")
 	s.logger.Info("smtp_auth_ok", slog.String("user", user))
+	return false
+}
+
+// authFailed replies to a failed AUTH attempt, counting it against the
+// per-IP brute-force budget (#50). Malformed credentials count the same
+// as wrong ones — scanners produce both. When the budget is exhausted
+// the reply is a 421 and the caller must close the session.
+func (s *session) authFailed(msg535, user string) (closeSession bool) {
+	if user != "" {
+		s.logger.Info("smtp_auth_failed", slog.String("user", user))
+	} else {
+		s.logger.Info("smtp_auth_failed", slog.String("reason", "malformed_credentials"))
+	}
+	if s.l.authFailureExceeded(remoteIPOf(s.conn)) {
+		_ = s.writeReply(421, "4.7.0 Too many failed AUTH attempts, closing connection")
+		s.logger.Info("smtp_auth_rate_limited")
+		return true
+	}
+	_ = s.writeReply(535, msg535)
+	return false
 }
 
 func (s *session) verifyUser(user, pass string) bool {
@@ -364,38 +395,186 @@ func (s *session) handleDATA() {
 		return
 	}
 
-	// Hand off to the outbound transport.
-	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
+	// Hand off to the outbound transport. SendWithRetry applies the
+	// FR19-22 retry policy (one retry on transient/429), shared with
+	// the HTTP ingress per ADR-12's ingress-agnostic egress (issue
+	// #59); previously the SMTP path called Send directly and returned
+	// an immediate 451 on errors the HTTP path would have retried.
+	ctx, cancel := context.WithTimeout(context.Background(), sendTimeout)
 	defer cancel()
 	submissionID := uuid.NewString()
-	result, sendErr := s.l.transport.Send(ctx, msg)
+	msg.SubmissionID = submissionID // FR89; Fields stays nil for SMTP
+
+	// FR86: drop suppressed recipients before the send. All suppressed
+	// → 250 (terminally handled; a 5xx would make the client retry mail
+	// that must never send) with nothing delivered.
+	var suppressedCount int
+	msg.To, suppressedCount = s.filterSuppressed(msg.To)
+	if suppressedCount > 0 && s.l.recorder != nil {
+		s.l.recorder.Suppressed(smtpEndpointLabel, suppressedCount)
+	}
+	if len(msg.To) == 0 {
+		s.recordSuppressed(submissionID, msg)
+		_ = s.writeReply(250, "2.1.5 OK suppressed as "+submissionID)
+		s.logger.Info("smtp_submission_suppressed",
+			slog.String("submission_id", submissionID),
+			slog.Int("recipients", suppressedCount),
+		)
+		s.resetTransaction()
+		return
+	}
+
+	// FR77: persist pre-send (status "sending") so a crash mid-send is
+	// recoverable (NFR28). Best-effort; degraded storage never blocks.
+	persisted, queueable := s.recordSubmission(submissionID, msg)
+
+	sendStart := time.Now()
+	result, sendErr := transport.SendWithRetry(ctx, s.l.transport, msg, s.logger)
 	if sendErr != nil {
-		_ = s.writeReply(451, "4.0.0 Upstream transport failed")
+		// FR78: with storage available, transient exhaustion queues and
+		// the relay OWNS the retry — reply 250, because a 451 would make
+		// the client retry a send Posthorn is already going to retry,
+		// double-sending when both succeed.
+		if queueable && transport.IsRetryable(sendErr) {
+			if qerr := s.l.gate.Store().Enqueue(submissionID, time.Now()); qerr != nil {
+				s.l.gate.ReportError(qerr)
+			} else {
+				if s.l.recorder != nil {
+					s.l.recorder.Queued(smtpEndpointLabel, s.l.cfg.Transport.Type)
+				}
+				s.logger.Warn("smtp_submission_queued",
+					slog.String("submission_id", submissionID),
+					slog.String("error", sendErr.Error()),
+				)
+				_ = s.writeReply(250, "2.0.0 OK accepted for retry as "+submissionID)
+				s.resetTransaction()
+				return
+			}
+		}
+		if persisted {
+			if serr := s.l.gate.Store().MarkStatus(submissionID, storage.StatusFailed, sendErr.Error()); serr != nil {
+				s.l.gate.ReportError(serr)
+			}
+		}
+		s.recordSendFailed(sendErr)
 		s.logger.Error("smtp_submission_failed",
 			slog.String("submission_id", submissionID),
 			slog.String("error", sendErr.Error()),
 		)
-		s.recordSendFailed(sendErr)
+		_ = s.writeReply(451, "4.0.0 Upstream transport failed")
 		s.resetTransaction()
 		return
 	}
-	_ = s.writeReply(250, "2.0.0 OK queued as "+submissionID)
+	if persisted {
+		if serr := s.l.gate.Store().MarkSent(submissionID, result.MessageID, time.Now()); serr != nil {
+			s.l.gate.ReportError(serr)
+		}
+	}
+	// Record the outcome before acknowledging it. Once the client holds
+	// the reply, the send must already be visible on /metrics and in the
+	// log; replying first left a window where a scrape taken on the 250
+	// showed nothing (the TestSMTP_RecorderWired flake, #43). The queued
+	// and failed paths above follow the same order.
+	s.recordSendOk(time.Since(sendStart))
 	s.logger.Info("smtp_submission_sent",
 		slog.String("submission_id", submissionID),
 		slog.String("transport_message_id", result.MessageID),
 		slog.Int64("size_bytes", n),
 	)
-	s.recordSendOk()
+	_ = s.writeReply(250, "2.0.0 OK queued as "+submissionID)
 	s.resetTransaction()
 }
 
-func (s *session) recordSendOk() {
+// recordSubmission persists the pre-send row for an SMTP submission
+// (FR77). SMTP has no form fields and no strip_client_ip knob; the
+// session's remote IP is recorded, matching the NFR23 session log.
+func (s *session) recordSubmission(id string, msg transport.Message) (persisted, queueable bool) {
+	g := s.l.gate
+	if g == nil || !g.Healthy() {
+		return false, false
+	}
+	host, _, err := net.SplitHostPort(s.conn.RemoteAddr().String())
+	if err != nil {
+		host = s.conn.RemoteAddr().String()
+	}
+	sub := storage.Submission{
+		ID:        id,
+		Endpoint:  smtpEndpointLabel,
+		Transport: s.l.cfg.Transport.Type,
+		From:      msg.From,
+		ToAddrs:   msg.To,
+		ReplyTo:   msg.ReplyTo,
+		Subject:   msg.Subject,
+		BodyText:  msg.BodyText,
+		BodyHTML:  msg.BodyHTML,
+		ClientIP:  host,
+		Status:    storage.StatusSending,
+		CreatedAt: time.Now(),
+	}
+	if err := g.Store().RecordSubmission(sub); err != nil {
+		g.ReportError(err)
+		return false, false
+	}
+	return true, true
+}
+
+// smtpEndpointLabel is the endpoint label for metrics and the
+// submission log — the SMTP listener has no HTTP path. Matches the
+// constant in cmd/posthorn's worker transport map.
+const smtpEndpointLabel = "smtp_listener"
+
+// filterSuppressed drops suppressed recipients (FR86). Without storage
+// (or degraded) everything passes — v1.x untouched; lookup errors fail
+// open per-recipient (mail first, NFR27).
+func (s *session) filterSuppressed(to []string) (remaining []string, suppressed int) {
+	g := s.l.gate
+	if g == nil || !g.Healthy() {
+		return to, 0
+	}
+	remaining = make([]string, 0, len(to))
+	for _, addr := range to {
+		_, ok, err := g.Store().SuppressionFor(addr)
+		if err != nil {
+			g.ReportError(err)
+			remaining = append(remaining, addr)
+			continue
+		}
+		if ok {
+			suppressed++
+			continue
+		}
+		remaining = append(remaining, addr)
+	}
+	return remaining, suppressed
+}
+
+// recordSuppressed logs an all-recipients-suppressed submission.
+func (s *session) recordSuppressed(id string, msg transport.Message) {
+	g := s.l.gate
+	if g == nil || !g.Healthy() {
+		return
+	}
+	err := g.Store().RecordSubmission(storage.Submission{
+		ID:        id,
+		Endpoint:  smtpEndpointLabel,
+		Transport: s.l.cfg.Transport.Type,
+		From:      msg.From,
+		Subject:   msg.Subject,
+		Status:    storage.StatusSuppressed,
+		CreatedAt: time.Now(),
+	})
+	if err != nil {
+		g.ReportError(err)
+	}
+}
+
+func (s *session) recordSendOk(latency time.Duration) {
 	if s.l.recorder == nil {
 		return
 	}
-	// Use a synthetic "smtp" ingress label so operators can split
+	// The "smtp_listener" endpoint label lets operators split
 	// inbound-via-HTTP from inbound-via-SMTP in metrics.
-	s.l.recorder.Sent("smtp_listener", s.l.cfg.Transport.Type, 0)
+	s.l.recorder.Sent(smtpEndpointLabel, s.l.cfg.Transport.Type, latency)
 }
 
 func (s *session) recordSendFailed(err error) {
@@ -404,31 +583,12 @@ func (s *session) recordSendFailed(err error) {
 	}
 	cls := "unknown"
 	var te *transport.TransportError
-	if asTransportError(err, &te) {
+	if errors.As(err, &te) {
 		cls = te.Class.String()
 	}
 	s.l.recorder.Failed("smtp_listener", s.l.cfg.Transport.Type, cls)
 }
 
-// asTransportError is a small wrapper around errors.As to avoid an
-// extra import line at the call site.
-func asTransportError(err error, out **transport.TransportError) bool {
-	for cur := err; cur != nil; cur = unwrap(cur) {
-		if te, ok := cur.(*transport.TransportError); ok {
-			*out = te
-			return true
-		}
-	}
-	return false
-}
-
-func unwrap(err error) error {
-	if u, ok := err.(interface{ Unwrap() error }); ok {
-		return u.Unwrap()
-	}
-	return nil
-}
-
 func (s *session) resetTransaction() {
 	s.mailFrom = ""
 	s.rcptTo = nil
diff --git a/core/spam/verdict.go b/core/spam/verdict.go
new file mode 100644
index 0000000..2e081fc
--- /dev/null
+++ b/core/spam/verdict.go
@@ -0,0 +1,45 @@
+package spam
+
+// Verdict is a spam check's decision plus everything the handler needs to
+// render the outcome: the response shape, the log line, and the metric
+// label. Collecting these into one value lets the gateway apply a single
+// mapping (log + metric + response) for every check instead of a bespoke
+// inline block per check — so adding a check is a new builder entry, not
+// another branch in ServeHTTP.
+//
+// The zero Verdict means "not blocked; continue the pipeline."
+type Verdict struct {
+	// Blocked is false for a passing check. When false, all other fields
+	// are ignored.
+	Blocked bool
+
+	// Silent selects the response when Blocked. true → accept-and-discard
+	// with a 200 in the success body shape (the honeypot behavior, so a
+	// bot can't distinguish rejection from success). false → reject with
+	// Status.
+	Silent bool
+
+	// Status is the HTTP status for a non-silent block. Zero means 403.
+	Status int
+
+	// Kind is the operator-facing check name — the metrics label and the
+	// log "kind" field. Never submitter content (NFR24). E.g. "origin",
+	// "honeypot", "csrf".
+	Kind string
+
+	// Event is the structured-log message. Empty means "spam_blocked".
+	// The CSRF check sets "csrf_rejected" to preserve its distinct event.
+	Event string
+
+	// Reason is optional log detail (the specific check that fired).
+	Reason string
+
+	// FailedOpen marks a non-blocking verdict from a check whose provider
+	// errored and was configured to fail open (reputation). The submission
+	// continues, but the handler logs and meters it so a sustained-outage
+	// bypass window is visible. Ignored when Blocked is true.
+	FailedOpen bool
+}
+
+// Blocks constructs a hard-reject Verdict (403 unless Status is set later).
+func Blocks(kind string) Verdict { return Verdict{Blocked: true, Kind: kind} }
diff --git a/core/storage/forwardqueue.go b/core/storage/forwardqueue.go
new file mode 100644
index 0000000..b7843a7
--- /dev/null
+++ b/core/storage/forwardqueue.go
@@ -0,0 +1,98 @@
+package storage
+
+import (
+	"database/sql"
+	"errors"
+	"fmt"
+	"time"
+)
+
+// Forward queue for lifecycle-event callbacks (FR84). Same sync-first
+// posture as the mail queue: the inline forward attempt happens in the
+// event handler; only transient/rate-limited failures land here, and
+// the forwarder worker replays them on the shared RetryBackoff ladder.
+//
+// Unlike mail, an event that exhausts its ladder is deleted (with a
+// log), not dead-lettered to a table — events are telemetry about mail,
+// not mail; the submission log still holds the underlying truth.
+
+// PendingForward is one queued callback delivery. Payload is the exact
+// normalized-event JSON to POST; the webhook URL and secret are
+// resolved from config at send time so secrets never persist (NFR29).
+type PendingForward struct {
+	ID       int64
+	Endpoint string
+	Payload  []byte
+	Attempt  int
+}
+
+// EnqueueForward stores a callback for background retry, due after the
+// first backoff step.
+func (s *Store) EnqueueForward(endpoint string, payload []byte, now time.Time) error {
+	_, err := s.db.Exec(`
+		INSERT INTO lifecycle_queue (endpoint, payload, attempt, next_attempt_at)
+		VALUES (?, ?, 0, ?)`,
+		endpoint, payload, now.Add(RetryBackoff[0]).Unix())
+	if err != nil {
+		return fmt.Errorf("storage: enqueue forward: %w", err)
+	}
+	return nil
+}
+
+// ClaimDueForwards returns up to limit due callbacks. Rows stay in the
+// table until RecordForwardOutcome removes or reschedules them, so a
+// crash mid-forward re-delivers (at-least-once, same as mail).
+func (s *Store) ClaimDueForwards(now time.Time, limit int) ([]PendingForward, error) {
+	rows, err := s.db.Query(`
+		SELECT id, endpoint, payload, attempt FROM lifecycle_queue
+		WHERE next_attempt_at <= ?
+		ORDER BY next_attempt_at LIMIT ?`, now.Unix(), limit)
+	if err != nil {
+		return nil, fmt.Errorf("storage: claim forwards: %w", err)
+	}
+	defer func() { _ = rows.Close() }()
+	var out []PendingForward
+	for rows.Next() {
+		var p PendingForward
+		if err := rows.Scan(&p.ID, &p.Endpoint, &p.Payload, &p.Attempt); err != nil {
+			return nil, fmt.Errorf("storage: claim forwards: %w", err)
+		}
+		out = append(out, p)
+	}
+	return out, rows.Err()
+}
+
+// RecordForwardOutcome finalizes an attempt: success or terminal
+// failure removes the row; a retryable failure bumps the attempt and
+// reschedules, deleting (dropped=true) once the ladder is exhausted.
+func (s *Store) RecordForwardOutcome(id int64, retryable bool, now time.Time) (dropped bool, err error) {
+	if !retryable {
+		_, err := s.db.Exec(`DELETE FROM lifecycle_queue WHERE id = ?`, id)
+		if err != nil {
+			return false, fmt.Errorf("storage: forward outcome: %w", err)
+		}
+		return false, nil
+	}
+	var attempt int
+	err = s.db.QueryRow(`SELECT attempt FROM lifecycle_queue WHERE id = ?`, id).Scan(&attempt)
+	if errors.Is(err, sql.ErrNoRows) {
+		return false, nil
+	}
+	if err != nil {
+		return false, fmt.Errorf("storage: forward outcome: %w", err)
+	}
+	attempt++
+	if attempt >= MaxAttempts {
+		if _, err := s.db.Exec(`DELETE FROM lifecycle_queue WHERE id = ?`, id); err != nil {
+			return false, fmt.Errorf("storage: forward outcome: %w", err)
+		}
+		return true, nil
+	}
+	_, err = s.db.Exec(`
+		UPDATE lifecycle_queue SET attempt = ?, next_attempt_at = ? WHERE id = ?`,
+		attempt, now.Add(RetryBackoff[attempt]).Unix(), id)
+	if err != nil {
+		return false, fmt.Errorf("storage: forward outcome: %w", err)
+	}
+	return false, nil
+}
diff --git a/core/storage/gate.go b/core/storage/gate.go
new file mode 100644
index 0000000..a0ab7dd
--- /dev/null
+++ b/core/storage/gate.go
@@ -0,0 +1,129 @@
+package storage
+
+import (
+	"context"
+	"log/slog"
+	"sync/atomic"
+	"time"
+)
+
+// Gate wraps a Store with the degrade switch (FR80, NFR27). Callers ask
+// Healthy() before persisting; when the answer is false they skip
+// storage entirely and the gateway behaves exactly like v1.x — mail
+// keeps flowing, nothing persists, no 202s are offered.
+//
+// State transitions are driven two ways: the periodic canary probe
+// (authoritative, both directions) and ReportError (fast downgrade when
+// a live write fails between probes; only a probe brings health back).
+type Gate struct {
+	store   *Store
+	logger  *slog.Logger
+	healthy atomic.Bool
+}
+
+// NewGate wraps store, starting healthy.
+func NewGate(store *Store, logger *slog.Logger) *Gate {
+	g := &Gate{store: store, logger: logger}
+	g.healthy.Store(true)
+	return g
+}
+
+// Store returns the underlying store. Callers must check Healthy first.
+func (g *Gate) Store() *Store { return g.store }
+
+// Healthy reports whether persistence is currently trusted.
+func (g *Gate) Healthy() bool { return g.healthy.Load() }
+
+// ReportError downgrades immediately after a live write failure. The
+// canary probe owns recovery.
+func (g *Gate) ReportError(err error) {
+	if g.healthy.CompareAndSwap(true, false) {
+		g.logger.Error("storage_degraded",
+			slog.String("error", err.Error()),
+			slog.String("effect", "mail flow continues synchronously; persistence and queueing paused"),
+		)
+	}
+}
+
+func (g *Gate) setFromProbe(err error) {
+	if err == nil {
+		if g.healthy.CompareAndSwap(false, true) {
+			g.logger.Info("storage_recovered")
+		}
+		return
+	}
+	if g.healthy.CompareAndSwap(true, false) {
+		g.logger.Error("storage_degraded",
+			slog.String("error", err.Error()),
+			slog.String("effect", "mail flow continues synchronously; persistence and queueing paused"),
+		)
+	}
+}
+
+// MaintenanceHooks observe the maintenance loop for metrics wiring.
+// Nil funcs are skipped.
+type MaintenanceHooks struct {
+	OnHealth func(healthy bool)
+	OnDepth  func(depth int)
+}
+
+// RunMaintenance runs the canary probe (FR80) and retention pruning
+// (FR79) until ctx is canceled. probeInterval defaults to 15s,
+// pruneInterval to 1h. Pruning only runs while healthy.
+func (g *Gate) RunMaintenance(ctx context.Context, probeInterval, pruneInterval, retention time.Duration, hooks MaintenanceHooks) {
+	if probeInterval <= 0 {
+		probeInterval = 15 * time.Second
+	}
+	if pruneInterval <= 0 {
+		pruneInterval = time.Hour
+	}
+	probe := time.NewTicker(probeInterval)
+	prune := time.NewTicker(pruneInterval)
+	defer probe.Stop()
+	defer prune.Stop()
+
+	// Immediate first probe so /healthz is accurate at startup, not
+	// after the first interval.
+	g.probeOnce(hooks)
+
+	for {
+		select {
+		case <-ctx.Done():
+			return
+		case <-probe.C:
+			g.probeOnce(hooks)
+		case <-prune.C:
+			if !g.Healthy() || retention <= 0 {
+				continue
+			}
+			n, err := g.store.Prune(time.Now().Add(-retention))
+			if err != nil {
+				g.logger.Error("storage_prune_failed", slog.String("error", err.Error()))
+				continue
+			}
+			ni, err := g.store.PruneIdempotency(time.Now())
+			if err != nil {
+				g.logger.Error("storage_prune_failed", slog.String("error", err.Error()))
+				continue
+			}
+			if n+ni > 0 {
+				g.logger.Info("storage_pruned",
+					slog.Int64("submission_rows", n),
+					slog.Int64("idempotency_rows", ni))
+			}
+		}
+	}
+}
+
+func (g *Gate) probeOnce(hooks MaintenanceHooks) {
+	err := g.store.Probe(time.Now())
+	g.setFromProbe(err)
+	if hooks.OnHealth != nil {
+		hooks.OnHealth(g.Healthy())
+	}
+	if hooks.OnDepth != nil && g.Healthy() {
+		if depth, derr := g.store.QueueDepth(); derr == nil {
+			hooks.OnDepth(depth)
+		}
+	}
+}
diff --git a/core/storage/idem.go b/core/storage/idem.go
new file mode 100644
index 0000000..2bbdd54
--- /dev/null
+++ b/core/storage/idem.go
@@ -0,0 +1,71 @@
+package storage
+
+import (
+	"database/sql"
+	"encoding/json"
+	"fmt"
+	"time"
+)
+
+// idemRecord is the serialized form of a cached idempotent response.
+// Body round-trips through JSON's base64 []byte encoding.
+type idemRecord struct {
+	Status      int    `json:"status"`
+	ContentType string `json:"content_type"`
+	Body        []byte `json:"body"`
+}
+
+// PutIdempotent stores a response under (key, endpoint) until expiresAt
+// (FR81). Same-key overwrites are last-write-wins — the caller already
+// serialized via the in-flight claim.
+func (s *Store) PutIdempotent(key, endpoint string, status int, contentType string, body []byte, expiresAt time.Time) error {
+	blob, err := json.Marshal(idemRecord{Status: status, ContentType: contentType, Body: body})
+	if err != nil {
+		return fmt.Errorf("storage: marshal idempotent response: %w", err)
+	}
+	_, err = s.db.Exec(`
+		INSERT INTO idempotency (key, endpoint, response, expires_at)
+		VALUES (?, ?, ?, ?)
+		ON CONFLICT(key, endpoint) DO UPDATE SET
+		  response = excluded.response, expires_at = excluded.expires_at`,
+		key, endpoint, blob, expiresAt.Unix())
+	if err != nil {
+		return fmt.Errorf("storage: put idempotent: %w", err)
+	}
+	return nil
+}
+
+// GetIdempotent fetches a TTL-valid cached response. Expired rows are
+// misses (background pruning removes them; correctness doesn't depend
+// on the pruner's timing).
+func (s *Store) GetIdempotent(key, endpoint string, now time.Time) (status int, contentType string, body []byte, ok bool, err error) {
+	var blob []byte
+	var expiresAt int64
+	row := s.db.QueryRow(
+		`SELECT response, expires_at FROM idempotency WHERE key = ? AND endpoint = ?`,
+		key, endpoint)
+	if err := row.Scan(&blob, &expiresAt); err != nil {
+		if err == sql.ErrNoRows {
+			return 0, "", nil, false, nil
+		}
+		return 0, "", nil, false, fmt.Errorf("storage: get idempotent: %w", err)
+	}
+	if now.Unix() >= expiresAt {
+		return 0, "", nil, false, nil
+	}
+	var rec idemRecord
+	if err := json.Unmarshal(blob, &rec); err != nil {
+		return 0, "", nil, false, fmt.Errorf("storage: decode idempotent response: %w", err)
+	}
+	return rec.Status, rec.ContentType, rec.Body, true, nil
+}
+
+// PruneIdempotency deletes expired rows (FR81 background cleanup).
+func (s *Store) PruneIdempotency(now time.Time) (int64, error) {
+	res, err := s.db.Exec(`DELETE FROM idempotency WHERE expires_at <= ?`, now.Unix())
+	if err != nil {
+		return 0, fmt.Errorf("storage: prune idempotency: %w", err)
+	}
+	n, _ := res.RowsAffected()
+	return n, nil
+}
diff --git a/core/storage/queue.go b/core/storage/queue.go
new file mode 100644
index 0000000..bf48211
--- /dev/null
+++ b/core/storage/queue.go
@@ -0,0 +1,169 @@
+package storage
+
+import (
+	"database/sql"
+	"fmt"
+	"time"
+)
+
+// Retry policy for the background queue (FR78, ADR-21). The queue only
+// ever holds sends whose inline FR19-22 retries exhausted on a
+// transient/rate-limited failure — terminal failures never enqueue.
+//
+// Attempt N (0-based) schedules its next try RetryBackoff[N] after the
+// failure; after MaxAttempts failures the submission dead-letters as
+// status "failed". No stored jitter: this is a single-instance system
+// (NFR26), so there is no herd to spread — the worker's own polling
+// cadence provides natural dispersion.
+var RetryBackoff = []time.Duration{
+	1 * time.Minute,
+	4 * time.Minute,
+	16 * time.Minute,
+	64 * time.Minute,
+	256 * time.Minute,
+}
+
+// MaxAttempts is the number of background failures before dead-letter.
+// Kept equal to len(RetryBackoff) — one scheduled wait per allowed
+// attempt (asserted in tests since a var can't be a const expression).
+var MaxAttempts = len(RetryBackoff)
+
+// Enqueue moves a submission into the retry queue (FR78): queue row at
+// attempt 0 due after the first backoff step, submission status
+// "queued". Idempotent per submission.
+func (s *Store) Enqueue(id string, now time.Time) error {
+	return s.inTx(func(tx *sql.Tx) error {
+		if _, err := tx.Exec(`
+			INSERT INTO retry_queue (submission_id, attempt, next_attempt_at)
+			VALUES (?, 0, ?)
+			ON CONFLICT(submission_id) DO NOTHING`,
+			id, now.Add(RetryBackoff[0]).Unix()); err != nil {
+			return err
+		}
+		_, err := tx.Exec(
+			`UPDATE submissions SET status = ? WHERE id = ?`, StatusQueued, id)
+		return err
+	})
+}
+
+// DueRetry is a claimed queue entry: the full submission plus its
+// attempt counter (the number of background failures so far).
+type DueRetry struct {
+	Submission
+	Attempt int
+}
+
+// ClaimDue returns up to limit entries whose next_attempt_at has
+// passed, marking their submissions "sending". A crash after a claim
+// is safe: Open's recovery moves "sending" rows straight back to the
+// queue, preserving the attempt count (the queue row survives a claim
+// and is only removed on MarkSent or dead-letter).
+func (s *Store) ClaimDue(now time.Time, limit int) ([]DueRetry, error) {
+	rows, err := s.db.Query(`
+		SELECT submission_id, attempt FROM retry_queue
+		WHERE next_attempt_at <= ?
+		ORDER BY next_attempt_at
+		LIMIT ?`, now.Unix(), limit)
+	if err != nil {
+		return nil, fmt.Errorf("storage: claim due: %w", err)
+	}
+	type entry struct {
+		id      string
+		attempt int
+	}
+	var entries []entry
+	for rows.Next() {
+		var e entry
+		if err := rows.Scan(&e.id, &e.attempt); err != nil {
+			_ = rows.Close()
+			return nil, fmt.Errorf("storage: claim due: %w", err)
+		}
+		entries = append(entries, e)
+	}
+	_ = rows.Close()
+	if err := rows.Err(); err != nil {
+		return nil, fmt.Errorf("storage: claim due: %w", err)
+	}
+
+	var due []DueRetry
+	for _, e := range entries {
+		sub, ok, err := s.GetSubmission(e.id)
+		if err != nil {
+			return due, err
+		}
+		if !ok {
+			// Orphaned queue row (shouldn't happen given the FK, but a
+			// missing parent must not wedge the queue): drop it.
+			_, _ = s.db.Exec(`DELETE FROM retry_queue WHERE submission_id = ?`, e.id)
+			continue
+		}
+		if err := s.MarkStatus(e.id, StatusSending, sub.LastError); err != nil {
+			return due, err
+		}
+		sub.Status = StatusSending
+		due = append(due, DueRetry{Submission: sub, Attempt: e.attempt})
+	}
+	return due, nil
+}
+
+// RecordRetryFailure bumps the attempt counter after a failed
+// background try. Once MaxAttempts is reached the submission
+// dead-letters: queue row removed, status "failed" (FR78). Otherwise
+// the next attempt is scheduled per RetryBackoff and the submission
+// returns to "queued". Returns whether the submission dead-lettered.
+func (s *Store) RecordRetryFailure(id, lastError string, now time.Time) (deadLettered bool, err error) {
+	err = s.inTx(func(tx *sql.Tx) error {
+		var attempt int
+		if err := tx.QueryRow(
+			`SELECT attempt FROM retry_queue WHERE submission_id = ?`, id).Scan(&attempt); err != nil {
+			return fmt.Errorf("read attempt: %w", err)
+		}
+		attempt++
+		if attempt >= MaxAttempts {
+			deadLettered = true
+			if _, err := tx.Exec(`DELETE FROM retry_queue WHERE submission_id = ?`, id); err != nil {
+				return err
+			}
+			_, err := tx.Exec(
+				`UPDATE submissions SET status = ?, last_error = ? WHERE id = ?`,
+				StatusFailed, lastError, id)
+			return err
+		}
+		if _, err := tx.Exec(`
+			UPDATE retry_queue SET attempt = ?, next_attempt_at = ? WHERE submission_id = ?`,
+			attempt, now.Add(RetryBackoff[attempt]).Unix(), id); err != nil {
+			return err
+		}
+		_, err := tx.Exec(
+			`UPDATE submissions SET status = ?, last_error = ? WHERE id = ?`,
+			StatusQueued, lastError, id)
+		return err
+	})
+	return deadLettered, err
+}
+
+// DeadLetter removes a submission from the queue and marks it failed
+// immediately, regardless of remaining attempts. Used when a background
+// retry hits a *terminal* transport error — the provider has said this
+// send will never succeed, so laddering further is noise (FR78).
+func (s *Store) DeadLetter(id, lastError string) error {
+	return s.inTx(func(tx *sql.Tx) error {
+		if _, err := tx.Exec(`DELETE FROM retry_queue WHERE submission_id = ?`, id); err != nil {
+			return err
+		}
+		_, err := tx.Exec(
+			`UPDATE submissions SET status = ?, last_error = ? WHERE id = ?`,
+			StatusFailed, lastError, id)
+		return err
+	})
+}
+
+// QueueDepth reports how many submissions are waiting or in flight —
+// the posthorn_retry_queue_depth gauge.
+func (s *Store) QueueDepth() (int, error) {
+	var n int
+	if err := s.db.QueryRow(`SELECT COUNT(*) FROM retry_queue`).Scan(&n); err != nil {
+		return 0, fmt.Errorf("storage: queue depth: %w", err)
+	}
+	return n, nil
+}
diff --git a/core/storage/storage.go b/core/storage/storage.go
new file mode 100644
index 0000000..1c51617
--- /dev/null
+++ b/core/storage/storage.go
@@ -0,0 +1,497 @@
+// Package storage is the v2.0 SQLite spine (FR76-FR81, ADR-20, ADR-21).
+//
+// It is entirely optional: without a `[storage]` config block nothing in
+// this package is constructed and every v1.x code path runs unchanged.
+// When configured, it provides the submission log, the retry queue, the
+// durable idempotency backend, and the suppression list — one file, one
+// process, one writer (NFR26).
+//
+// Failure posture (NFR27): callers treat any error from this package as
+// a degrade signal, never a reason to block mail. The gateway keeps
+// sending synchronously; it just stops persisting until the canary
+// probe reports recovery.
+//
+// The driver is modernc.org/sqlite — pure Go, preserving the
+// CGO_ENABLED=0 static multi-arch build. This is deliberately the
+// project's largest dependency; the reasoning and named costs live in
+// ADR-20. Everything SQLite touches stays behind this package.
+package storage
+
+import (
+	"database/sql"
+	"encoding/json"
+	"fmt"
+	"time"
+
+	_ "modernc.org/sqlite" // registers the "sqlite" database/sql driver
+)
+
+// schemaVersion is stamped into SQLite's user_version pragma.
+// Migrations are forward-only: Open applies every step from the file's
+// current version up to this constant.
+const schemaVersion = 1
+
+// Submission statuses. The visible lifecycle is
+// sending → sent | queued → sent | failed, plus suppressed for sends
+// refused at the suppression check. "sending" rows found at Open are
+// the crash window: they re-enter the queue, which is the documented
+// at-least-once duplicate risk (NFR28).
+const (
+	StatusSending    = "sending"
+	StatusSent       = "sent"
+	StatusQueued     = "queued"
+	StatusFailed     = "failed"
+	StatusSuppressed = "suppressed"
+)
+
+// Config mirrors the `[storage]` TOML block after parsing.
+type Config struct {
+	// Path is the SQLite file location. Required unless InMemory.
+	Path string
+
+	// InMemory uses a private in-memory database — tests only.
+	InMemory bool
+
+	// Retention bounds how long non-pending submission rows live.
+	// Zero means the config default (30d) was not applied by the caller;
+	// Store itself does not interpret zero specially — Prune receives
+	// an explicit cutoff.
+	Retention time.Duration
+
+	// MaxSize caps the database file size via SQLite's max_page_count
+	// (FR79) so Posthorn can never fill the disk on its own. Zero means
+	// no cap (the config layer applies the 1GB default).
+	MaxSize int64
+}
+
+// Store wraps the SQLite handle. All methods are safe for concurrent
+// use within one process; the pool is capped at a single connection,
+// which both serializes writers (SQLite wants that) and makes the
+// single-writer assumption structural rather than conventional.
+type Store struct {
+	db *sql.DB
+}
+
+// Open opens (creating if needed) the database, applies pragmas and
+// forward-only migrations, and recovers crash-window rows: submissions
+// stuck in "sending" from a previous process re-enter the retry queue
+// with an immediate next attempt (NFR28).
+func Open(cfg Config) (*Store, error) {
+	dsn := cfg.Path
+	if cfg.InMemory {
+		dsn = ":memory:"
+	}
+	if dsn == "" {
+		return nil, fmt.Errorf("storage: path is required unless in_memory = true")
+	}
+
+	db, err := sql.Open("sqlite", dsn)
+	if err != nil {
+		return nil, fmt.Errorf("storage: open %q: %w", dsn, err)
+	}
+	// One connection: serialized access, no SQLITE_BUSY dances, and the
+	// NFR26 single-writer stance enforced by construction. Throughput is
+	// not a concern at Posthorn volumes.
+	db.SetMaxOpenConns(1)
+
+	s := &Store{db: db}
+	if err := s.init(cfg); err != nil {
+		_ = db.Close()
+		return nil, err
+	}
+	return s, nil
+}
+
+func (s *Store) init(cfg Config) error {
+	pragmas := []string{
+		"PRAGMA busy_timeout = 5000",
+		"PRAGMA foreign_keys = ON",
+		// FULL over NORMAL: a power loss must not lose a committed
+		// queue entry — the queue's entire promise is surviving exactly
+		// that. Commit latency is irrelevant at our volumes.
+		"PRAGMA synchronous = FULL",
+	}
+	if !isMemory(cfg) {
+		pragmas = append(pragmas, "PRAGMA journal_mode = WAL")
+	}
+	for _, p := range pragmas {
+		if _, err := s.db.Exec(p); err != nil {
+			return fmt.Errorf("storage: %s: %w", p, err)
+		}
+	}
+
+	if cfg.MaxSize > 0 {
+		var pageSize int64
+		if err := s.db.QueryRow("PRAGMA page_size").Scan(&pageSize); err != nil || pageSize <= 0 {
+			return fmt.Errorf("storage: read page_size: %w", err)
+		}
+		pages := cfg.MaxSize / pageSize
+		if pages < 16 {
+			pages = 16 // floor: room for the schema itself
+		}
+		if _, err := s.db.Exec(fmt.Sprintf("PRAGMA max_page_count = %d", pages)); err != nil {
+			return fmt.Errorf("storage: set max_page_count: %w", err)
+		}
+	}
+
+	if err := s.migrate(); err != nil {
+		return err
+	}
+	return s.recoverInFlight()
+}
+
+func isMemory(cfg Config) bool {
+	return cfg.InMemory || cfg.Path == ":memory:"
+}
+
+func (s *Store) migrate() error {
+	var version int
+	if err := s.db.QueryRow("PRAGMA user_version").Scan(&version); err != nil {
+		return fmt.Errorf("storage: read user_version: %w", err)
+	}
+	if version > schemaVersion {
+		return fmt.Errorf("storage: database schema version %d is newer than this binary supports (%d) — refusing to open", version, schemaVersion)
+	}
+	if version < 1 {
+		if _, err := s.db.Exec(schemaV1); err != nil {
+			return fmt.Errorf("storage: apply schema v1: %w", err)
+		}
+	}
+	if version != schemaVersion {
+		if _, err := s.db.Exec(fmt.Sprintf("PRAGMA user_version = %d", schemaVersion)); err != nil {
+			return fmt.Errorf("storage: stamp user_version: %w", err)
+		}
+	}
+	return nil
+}
+
+const schemaV1 = `
+CREATE TABLE IF NOT EXISTS submissions (
+  id                   TEXT PRIMARY KEY,
+  endpoint             TEXT NOT NULL,
+  transport            TEXT NOT NULL DEFAULT '',
+  from_addr            TEXT NOT NULL DEFAULT '',
+  to_addrs             TEXT NOT NULL DEFAULT '[]',
+  reply_to             TEXT NOT NULL DEFAULT '',
+  subject              TEXT NOT NULL DEFAULT '',
+  body_text            TEXT NOT NULL DEFAULT '',
+  body_html            TEXT NOT NULL DEFAULT '',
+  fields               TEXT NOT NULL DEFAULT '{}',
+  attachments          TEXT NOT NULL DEFAULT '[]',
+  client_ip            TEXT NOT NULL DEFAULT '',
+  status               TEXT NOT NULL,
+  transport_message_id TEXT NOT NULL DEFAULT '',
+  last_error           TEXT NOT NULL DEFAULT '',
+  created_at           INTEGER NOT NULL,
+  sent_at              INTEGER
+);
+CREATE INDEX IF NOT EXISTS idx_submissions_created ON submissions(created_at);
+CREATE INDEX IF NOT EXISTS idx_submissions_msgid   ON submissions(transport_message_id);
+
+CREATE TABLE IF NOT EXISTS retry_queue (
+  submission_id   TEXT PRIMARY KEY REFERENCES submissions(id) ON DELETE CASCADE,
+  attempt         INTEGER NOT NULL DEFAULT 0,
+  next_attempt_at INTEGER NOT NULL
+);
+CREATE INDEX IF NOT EXISTS idx_retry_due ON retry_queue(next_attempt_at);
+
+CREATE TABLE IF NOT EXISTS idempotency (
+  key        TEXT NOT NULL,
+  endpoint   TEXT NOT NULL,
+  response   BLOB NOT NULL,
+  expires_at INTEGER NOT NULL,
+  PRIMARY KEY (key, endpoint)
+);
+CREATE INDEX IF NOT EXISTS idx_idem_expiry ON idempotency(expires_at);
+
+CREATE TABLE IF NOT EXISTS suppressions (
+  email           TEXT NOT NULL,
+  reason          TEXT NOT NULL,
+  source_endpoint TEXT NOT NULL DEFAULT '',
+  created_at      INTEGER NOT NULL,
+  PRIMARY KEY (email, reason)
+);
+
+CREATE TABLE IF NOT EXISTS canary (
+  id INTEGER PRIMARY KEY CHECK (id = 1),
+  at INTEGER NOT NULL
+);
+
+CREATE TABLE IF NOT EXISTS lifecycle_queue (
+  id              INTEGER PRIMARY KEY AUTOINCREMENT,
+  endpoint        TEXT NOT NULL,
+  payload         BLOB NOT NULL,
+  attempt         INTEGER NOT NULL DEFAULT 0,
+  next_attempt_at INTEGER NOT NULL
+);
+CREATE INDEX IF NOT EXISTS idx_lifecycle_due ON lifecycle_queue(next_attempt_at);
+`
+
+// recoverInFlight moves crash-window rows ("sending" at open) into the
+// retry queue with an immediate due time. This is the deliberate
+// at-least-once choice from ADR-21: the provider may have accepted the
+// send before the crash, and a duplicate beats silent loss.
+func (s *Store) recoverInFlight() error {
+	_, err := s.db.Exec(`
+		INSERT OR IGNORE INTO retry_queue (submission_id, attempt, next_attempt_at)
+		SELECT id, 0, 0 FROM submissions WHERE status = ?`, StatusSending)
+	if err != nil {
+		return fmt.Errorf("storage: recover in-flight submissions: %w", err)
+	}
+	_, err = s.db.Exec(
+		`UPDATE submissions SET status = ? WHERE status = ?`, StatusQueued, StatusSending)
+	if err != nil {
+		return fmt.Errorf("storage: recover in-flight submissions: %w", err)
+	}
+	return nil
+}
+
+// Submission is one row of the submission log (FR77). ToAddrs and
+// Fields marshal to JSON columns. For endpoints with
+// log_failed_submissions = false, the caller records metadata only:
+// content fields stay empty and the row is queue-ineligible.
+type Submission struct {
+	ID                 string
+	Endpoint           string
+	Transport          string
+	From               string
+	ToAddrs            []string
+	ReplyTo            string
+	Subject            string
+	BodyText           string
+	BodyHTML           string
+	Fields             map[string][]string
+	Attachments        []Attachment
+	ClientIP           string
+	Status             string
+	TransportMessageID string
+	LastError          string
+	CreatedAt          time.Time
+	SentAt             time.Time // zero when unsent
+}
+
+// Attachment mirrors transport.Attachment for persistence (FR92 —
+// queued sends must replay with their files). Data JSON-encodes as
+// base64.
+type Attachment struct {
+	Filename    string `json:"filename"`
+	ContentType string `json:"content_type"`
+	Data        []byte `json:"data"`
+}
+
+// RecordSubmission inserts a new row (FR77).
+func (s *Store) RecordSubmission(sub Submission) error {
+	toJSON, err := json.Marshal(orEmptySlice(sub.ToAddrs))
+	if err != nil {
+		return fmt.Errorf("storage: marshal to_addrs: %w", err)
+	}
+	fieldsJSON, err := json.Marshal(orEmptyMap(sub.Fields))
+	if err != nil {
+		return fmt.Errorf("storage: marshal fields: %w", err)
+	}
+	atts := sub.Attachments
+	if atts == nil {
+		atts = []Attachment{}
+	}
+	attJSON, err := json.Marshal(atts)
+	if err != nil {
+		return fmt.Errorf("storage: marshal attachments: %w", err)
+	}
+	var sentAt any
+	if !sub.SentAt.IsZero() {
+		sentAt = sub.SentAt.Unix()
+	}
+	_, err = s.db.Exec(`
+		INSERT INTO submissions
+		  (id, endpoint, transport, from_addr, to_addrs, reply_to, subject,
+		   body_text, body_html, fields, attachments, client_ip, status,
+		   transport_message_id, last_error, created_at, sent_at)
+		VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
+		sub.ID, sub.Endpoint, sub.Transport, sub.From, string(toJSON), sub.ReplyTo,
+		sub.Subject, sub.BodyText, sub.BodyHTML, string(fieldsJSON), string(attJSON),
+		sub.ClientIP, sub.Status, sub.TransportMessageID, sub.LastError,
+		sub.CreatedAt.Unix(), sentAt)
+	if err != nil {
+		return fmt.Errorf("storage: record submission: %w", err)
+	}
+	return nil
+}
+
+// MarkSent finalizes a row after provider acceptance and removes any
+// queue entry.
+func (s *Store) MarkSent(id, transportMessageID string, at time.Time) error {
+	return s.inTx(func(tx *sql.Tx) error {
+		if _, err := tx.Exec(`
+			UPDATE submissions
+			SET status = ?, transport_message_id = ?, sent_at = ?, last_error = ''
+			WHERE id = ?`, StatusSent, transportMessageID, at.Unix(), id); err != nil {
+			return err
+		}
+		_, err := tx.Exec(`DELETE FROM retry_queue WHERE submission_id = ?`, id)
+		return err
+	})
+}
+
+// MarkStatus updates status + last_error without touching sent_at.
+func (s *Store) MarkStatus(id, status, lastError string) error {
+	_, err := s.db.Exec(
+		`UPDATE submissions SET status = ?, last_error = ? WHERE id = ?`,
+		status, lastError, id)
+	if err != nil {
+		return fmt.Errorf("storage: mark %s: %w", status, err)
+	}
+	return nil
+}
+
+// GetSubmission fetches one row by ID.
+func (s *Store) GetSubmission(id string) (Submission, bool, error) {
+	return s.scanOne(`WHERE id = ?`, id)
+}
+
+// FindByMessageID resolves a provider message ID back to the
+// originating submission — the lifecycle-event correlation step (FR83).
+func (s *Store) FindByMessageID(transportMessageID string) (Submission, bool, error) {
+	if transportMessageID == "" {
+		return Submission{}, false, nil
+	}
+	return s.scanOne(`WHERE transport_message_id = ? ORDER BY created_at DESC LIMIT 1`, transportMessageID)
+}
+
+func (s *Store) scanOne(where string, args ...any) (Submission, bool, error) {
+	row := s.db.QueryRow(`
+		SELECT id, endpoint, transport, from_addr, to_addrs, reply_to, subject,
+		       body_text, body_html, fields, attachments, client_ip, status,
+		       transport_message_id, last_error, created_at, sent_at
+		FROM submissions `+where, args...)
+
+	var sub Submission
+	var toJSON, fieldsJSON, attJSON string
+	var createdAt int64
+	var sentAt sql.NullInt64
+	err := row.Scan(&sub.ID, &sub.Endpoint, &sub.Transport, &sub.From, &toJSON,
+		&sub.ReplyTo, &sub.Subject, &sub.BodyText, &sub.BodyHTML, &fieldsJSON,
+		&attJSON, &sub.ClientIP, &sub.Status, &sub.TransportMessageID, &sub.LastError,
+		&createdAt, &sentAt)
+	if err == sql.ErrNoRows {
+		return Submission{}, false, nil
+	}
+	if err != nil {
+		return Submission{}, false, fmt.Errorf("storage: get submission: %w", err)
+	}
+	if err := json.Unmarshal([]byte(toJSON), &sub.ToAddrs); err != nil {
+		return Submission{}, false, fmt.Errorf("storage: decode to_addrs: %w", err)
+	}
+	if err := json.Unmarshal([]byte(fieldsJSON), &sub.Fields); err != nil {
+		return Submission{}, false, fmt.Errorf("storage: decode fields: %w", err)
+	}
+	if err := json.Unmarshal([]byte(attJSON), &sub.Attachments); err != nil {
+		return Submission{}, false, fmt.Errorf("storage: decode attachments: %w", err)
+	}
+	if len(sub.Attachments) == 0 {
+		sub.Attachments = nil
+	}
+	sub.CreatedAt = time.Unix(createdAt, 0).UTC()
+	if sentAt.Valid {
+		sub.SentAt = time.Unix(sentAt.Int64, 0).UTC()
+	}
+	return sub, true, nil
+}
+
+// ListSubmissions returns up to limit rows, newest first — FR77's
+// "queryable" acceptance. Serves tests today and the CLI/admin surface
+// later; operators can always query the file directly with sqlite3.
+func (s *Store) ListSubmissions(limit int) ([]Submission, error) {
+	rows, err := s.db.Query(
+		`SELECT id FROM submissions ORDER BY created_at DESC, id LIMIT ?`, limit)
+	if err != nil {
+		return nil, fmt.Errorf("storage: list submissions: %w", err)
+	}
+	var ids []string
+	for rows.Next() {
+		var id string
+		if err := rows.Scan(&id); err != nil {
+			_ = rows.Close()
+			return nil, fmt.Errorf("storage: list submissions: %w", err)
+		}
+		ids = append(ids, id)
+	}
+	_ = rows.Close()
+	if err := rows.Err(); err != nil {
+		return nil, fmt.Errorf("storage: list submissions: %w", err)
+	}
+	subs := make([]Submission, 0, len(ids))
+	for _, id := range ids {
+		sub, ok, err := s.GetSubmission(id)
+		if err != nil {
+			return nil, err
+		}
+		if ok {
+			subs = append(subs, sub)
+		}
+	}
+	return subs, nil
+}
+
+// Prune deletes submission rows older than cutoff (FR79). Pending work
+// ("sending"/"queued") survives regardless of age; suppressions are a
+// different table and deliberately never pruned (ADR-23); idempotency
+// expiry is time-based via PruneIdempotency.
+func (s *Store) Prune(cutoff time.Time) (int64, error) {
+	res, err := s.db.Exec(`
+		DELETE FROM submissions
+		WHERE created_at < ? AND status NOT IN (?, ?)`,
+		cutoff.Unix(), StatusSending, StatusQueued)
+	if err != nil {
+		return 0, fmt.Errorf("storage: prune: %w", err)
+	}
+	n, _ := res.RowsAffected()
+	return n, nil
+}
+
+// Probe is the canary write (FR80): one upsert through the full write
+// path — SQLite, journal, filesystem. An error means the storage layer
+// is degraded; the caller flips healthz/metrics and stops persisting
+// until a later probe succeeds.
+func (s *Store) Probe(now time.Time) error {
+	_, err := s.db.Exec(
+		`INSERT INTO canary (id, at) VALUES (1, ?)
+		 ON CONFLICT(id) DO UPDATE SET at = excluded.at`, now.Unix())
+	if err != nil {
+		return fmt.Errorf("storage: canary probe: %w", err)
+	}
+	return nil
+}
+
+// Close closes the underlying handle.
+func (s *Store) Close() error {
+	return s.db.Close()
+}
+
+func (s *Store) inTx(fn func(*sql.Tx) error) error {
+	tx, err := s.db.Begin()
+	if err != nil {
+		return fmt.Errorf("storage: begin tx: %w", err)
+	}
+	if err := fn(tx); err != nil {
+		_ = tx.Rollback()
+		return fmt.Errorf("storage: %w", err)
+	}
+	if err := tx.Commit(); err != nil {
+		return fmt.Errorf("storage: commit: %w", err)
+	}
+	return nil
+}
+
+func orEmptySlice(s []string) []string {
+	if s == nil {
+		return []string{}
+	}
+	return s
+}
+
+func orEmptyMap(m map[string][]string) map[string][]string {
+	if m == nil {
+		return map[string][]string{}
+	}
+	return m
+}
diff --git a/core/storage/suppression.go b/core/storage/suppression.go
new file mode 100644
index 0000000..a76455e
--- /dev/null
+++ b/core/storage/suppression.go
@@ -0,0 +1,108 @@
+package storage
+
+import (
+	"database/sql"
+	"errors"
+	"fmt"
+	"strings"
+	"time"
+)
+
+// Suppression reasons (ADR-23). Bounce and complaint rows are written
+// by the lifecycle ingester (FR85); manual rows come from the
+// `posthorn suppressions` CLI (FR87). All shipped reasons are global —
+// per-endpoint scoping is reserved for future unsubscribe-class
+// reasons.
+const (
+	ReasonHardBounce    = "hard_bounce"
+	ReasonSpamComplaint = "spam_complaint"
+	ReasonManual        = "manual"
+)
+
+// Suppression is one row of the suppression list. Rows are exempt from
+// retention pruning by design: forgetting a bounce defeats the feature
+// (ADR-23). Erasure is the CLI's remove command.
+type Suppression struct {
+	Email          string
+	Reason         string
+	SourceEndpoint string
+	CreatedAt      time.Time
+}
+
+// normalizeEmail lower-cases for storage and lookup — suppression must
+// not be dodged by case variance.
+func normalizeEmail(email string) string {
+	return strings.ToLower(strings.TrimSpace(email))
+}
+
+// AddSuppression inserts a row. Idempotent per (email, reason): the
+// first observation wins and keeps its timestamp.
+func (s *Store) AddSuppression(email, reason, sourceEndpoint string, at time.Time) error {
+	email = normalizeEmail(email)
+	if email == "" {
+		return fmt.Errorf("storage: suppression email is empty")
+	}
+	_, err := s.db.Exec(`
+		INSERT INTO suppressions (email, reason, source_endpoint, created_at)
+		VALUES (?, ?, ?, ?)
+		ON CONFLICT(email, reason) DO NOTHING`,
+		email, reason, sourceEndpoint, at.Unix())
+	if err != nil {
+		return fmt.Errorf("storage: add suppression: %w", err)
+	}
+	return nil
+}
+
+// SuppressionFor reports whether email is suppressed under any reason
+// (all shipped reasons are global). With multiple rows the earliest wins
+// for reporting.
+func (s *Store) SuppressionFor(email string) (Suppression, bool, error) {
+	row := s.db.QueryRow(`
+		SELECT email, reason, source_endpoint, created_at
+		FROM suppressions WHERE email = ?
+		ORDER BY created_at, reason LIMIT 1`, normalizeEmail(email))
+	var sup Suppression
+	var createdAt int64
+	err := row.Scan(&sup.Email, &sup.Reason, &sup.SourceEndpoint, &createdAt)
+	if err != nil {
+		if errors.Is(err, sql.ErrNoRows) {
+			return Suppression{}, false, nil
+		}
+		return Suppression{}, false, fmt.Errorf("storage: suppression lookup: %w", err)
+	}
+	sup.CreatedAt = time.Unix(createdAt, 0).UTC()
+	return sup, true, nil
+}
+
+// RemoveSuppression deletes every reason-row for email (the CLI's
+// remove / GDPR-erasure path, FR87). Returns rows removed.
+func (s *Store) RemoveSuppression(email string) (int64, error) {
+	res, err := s.db.Exec(`DELETE FROM suppressions WHERE email = ?`, normalizeEmail(email))
+	if err != nil {
+		return 0, fmt.Errorf("storage: remove suppression: %w", err)
+	}
+	n, _ := res.RowsAffected()
+	return n, nil
+}
+
+// ListSuppressions returns rows ordered oldest-first, up to limit.
+func (s *Store) ListSuppressions(limit int) ([]Suppression, error) {
+	rows, err := s.db.Query(`
+		SELECT email, reason, source_endpoint, created_at
+		FROM suppressions ORDER BY created_at, email LIMIT ?`, limit)
+	if err != nil {
+		return nil, fmt.Errorf("storage: list suppressions: %w", err)
+	}
+	defer func() { _ = rows.Close() }()
+	var out []Suppression
+	for rows.Next() {
+		var sup Suppression
+		var createdAt int64
+		if err := rows.Scan(&sup.Email, &sup.Reason, &sup.SourceEndpoint, &createdAt); err != nil {
+			return nil, fmt.Errorf("storage: list suppressions: %w", err)
+		}
+		sup.CreatedAt = time.Unix(createdAt, 0).UTC()
+		out = append(out, sup)
+	}
+	return out, rows.Err()
+}
diff --git a/core/storage/worker.go b/core/storage/worker.go
new file mode 100644
index 0000000..b513607
--- /dev/null
+++ b/core/storage/worker.go
@@ -0,0 +1,182 @@
+package storage
+
+import (
+	"context"
+	"errors"
+	"log/slog"
+	"math/rand"
+	"time"
+
+	"github.com/craigmccaskill/posthorn/transport"
+)
+
+// SendFunc performs one delivery attempt for a queued submission. The
+// cmd wiring supplies it: resolve the endpoint's transport, call Send.
+// The background ladder IS the retry policy — implementations should
+// not add inline retries of their own.
+type SendFunc func(ctx context.Context, endpoint string, msg transport.Message) (transport.SendResult, error)
+
+// Hooks are optional observation points for metrics wiring. Nil funcs
+// are skipped. Endpoint is the only label-safe value passed (NFR24/30).
+type Hooks struct {
+	OnSent       func(endpoint string)
+	OnRetryAgain func(endpoint string)
+	OnDeadLetter func(endpoint string)
+}
+
+// Worker drains the retry queue: one goroutine per process (NFR26),
+// polling on a jittered interval, claiming due entries and replaying
+// them through SendFunc.
+//
+// Failure classification mirrors FR19-22: transient / rate-limited
+// errors ladder via RecordRetryFailure; terminal errors (and the
+// defensive unknown class) dead-letter immediately — the provider has
+// said this send will never succeed.
+type Worker struct {
+	Store  *Store
+	Send   SendFunc
+	Logger *slog.Logger
+
+	// Interval between polls. Zero means the 30s default. Each wait is
+	// jittered ±20% so the poll never phase-locks with provider-side
+	// rate windows.
+	Interval time.Duration
+
+	// BatchSize caps claims per poll. Zero means 10.
+	BatchSize int
+
+	// Now is injected for tests. Nil means time.Now.
+	Now func() time.Time
+}
+
+func (w *Worker) interval() time.Duration {
+	if w.Interval <= 0 {
+		return 30 * time.Second
+	}
+	return w.Interval
+}
+
+func (w *Worker) batch() int {
+	if w.BatchSize <= 0 {
+		return 10
+	}
+	return w.BatchSize
+}
+
+func (w *Worker) now() time.Time {
+	if w.Now != nil {
+		return w.Now()
+	}
+	return time.Now()
+}
+
+// Run polls until ctx is canceled. Storage errors are logged and the
+// loop continues — a degraded disk must never crash the process
+// (NFR27); the canary probe owns surfacing that state.
+func (w *Worker) Run(ctx context.Context, hooks Hooks) {
+	for {
+		wait := w.interval()
+		jitter := time.Duration((rand.Float64()*0.4 - 0.2) * float64(wait))
+		select {
+		case <-ctx.Done():
+			return
+		case <-time.After(wait + jitter):
+		}
+		w.ProcessDue(ctx, hooks)
+	}
+}
+
+// ProcessDue performs one poll: claim due entries, attempt each,
+// record outcomes. Exposed for deterministic tests and for a final
+// drain during shutdown.
+func (w *Worker) ProcessDue(ctx context.Context, hooks Hooks) {
+	now := w.now()
+	due, err := w.Store.ClaimDue(now, w.batch())
+	if err != nil {
+		w.Logger.Error("queue_claim_failed", slog.String("error", err.Error()))
+		if len(due) == 0 {
+			return
+		}
+		// Partial claim: attempt what we got rather than stranding
+		// rows in "sending" until a restart.
+	}
+
+	for _, entry := range due {
+		if ctx.Err() != nil {
+			return
+		}
+		w.attempt(ctx, entry, hooks)
+	}
+}
+
+func (w *Worker) attempt(ctx context.Context, entry DueRetry, hooks Hooks) {
+	logger := w.Logger.With(
+		slog.String("submission_id", entry.ID),
+		slog.String("endpoint", entry.Endpoint),
+		slog.Int("attempt", entry.Attempt),
+	)
+
+	msg := transport.Message{
+		From:         entry.From,
+		To:           entry.ToAddrs,
+		ReplyTo:      entry.ReplyTo,
+		Subject:      entry.Subject,
+		BodyText:     entry.BodyText,
+		BodyHTML:     entry.BodyHTML,
+		SubmissionID: entry.ID,
+		Fields:       entry.Fields,
+	}
+	for _, a := range entry.Attachments {
+		msg.Attachments = append(msg.Attachments, transport.Attachment{
+			Filename: a.Filename, ContentType: a.ContentType, Data: a.Data,
+		})
+	}
+
+	res, err := w.Send(ctx, entry.Endpoint, msg)
+	if err == nil {
+		if serr := w.Store.MarkSent(entry.ID, res.MessageID, w.now()); serr != nil {
+			logger.Error("queued_send_record_failed", slog.String("error", serr.Error()))
+		}
+		logger.Info("queued_send_sent", slog.String("transport_message_id", res.MessageID))
+		if hooks.OnSent != nil {
+			hooks.OnSent(entry.Endpoint)
+		}
+		return
+	}
+
+	var terr *transport.TransportError
+	terminal := true // defensive: a non-TransportError contract bug is terminal
+	if errors.As(err, &terr) {
+		terminal = terr.Class != transport.ErrTransient && terr.Class != transport.ErrRateLimited
+	}
+
+	if terminal {
+		if serr := w.Store.DeadLetter(entry.ID, err.Error()); serr != nil {
+			logger.Error("queued_send_record_failed", slog.String("error", serr.Error()))
+		}
+		logger.Error("queued_send_dead_lettered", slog.String("error", err.Error()))
+		if hooks.OnDeadLetter != nil {
+			hooks.OnDeadLetter(entry.Endpoint)
+		}
+		return
+	}
+
+	dead, serr := w.Store.RecordRetryFailure(entry.ID, err.Error(), w.now())
+	if serr != nil {
+		logger.Error("queued_send_record_failed", slog.String("error", serr.Error()))
+		return
+	}
+	if dead {
+		logger.Error("queued_send_dead_lettered",
+			slog.String("error", err.Error()),
+			slog.String("reason", "max attempts exhausted"))
+		if hooks.OnDeadLetter != nil {
+			hooks.OnDeadLetter(entry.Endpoint)
+		}
+		return
+	}
+	logger.Warn("queued_send_retry_scheduled", slog.String("error", err.Error()))
+	if hooks.OnRetryAgain != nil {
+		hooks.OnRetryAgain(entry.Endpoint)
+	}
+}
diff --git a/core/template/htmltotext.go b/core/template/htmltotext.go
new file mode 100644
index 0000000..4890dc3
--- /dev/null
+++ b/core/template/htmltotext.go
@@ -0,0 +1,258 @@
+package template
+
+import (
+	"html"
+	"strings"
+)
+
+// HTMLToText converts rendered HTML into a plain-text approximation for
+// the multipart text/plain fallback part (FR72). It is deliberately a
+// bespoke ~150-line scanner, not an HTML-parser dependency (ADR-19):
+// the fallback part's fidelity requirement is "readable in a text-only
+// client," not "faithful layout."
+//
+// Behavior:
+//   - tags are stripped; block-level tags (p, div, h1-h6, li, tr, ...)
+//     become line breaks; <br> becomes a line break
+//   - <li> content is prefixed with "- "
+//   - <a href="...">text</a> becomes "text (href)" for http/https/mailto
+//     hrefs; the suffix is omitted when the link text already is the href
+//   - <style> and <script> element content is dropped entirely
+//   - comments are dropped; entities are decoded; whitespace is
+//     normalized (single spaces within lines, at most one blank line)
+//
+// Exported because the SMTP listener reuses it to derive a text part for
+// HTML-only inbound mail (FR75).
+func HTMLToText(src string) string {
+	var out strings.Builder
+	var anchor strings.Builder
+	inAnchor := false
+	anchorHref := ""
+	skipUntil := "" // non-empty while inside <style>/<script>
+
+	emit := func(s string) {
+		if inAnchor {
+			anchor.WriteString(s)
+		} else {
+			out.WriteString(s)
+		}
+	}
+
+	closeAnchor := func() {
+		text := anchor.String()
+		out.WriteString(text)
+		href := anchorHref
+		if href != "" && strings.TrimSpace(html.UnescapeString(text)) != html.UnescapeString(href) {
+			out.WriteString(" (" + href + ")")
+		}
+		anchor.Reset()
+		anchorHref = ""
+		inAnchor = false
+	}
+
+	i, n := 0, len(src)
+	for i < n {
+		c := src[i]
+		if c != '<' {
+			if skipUntil == "" {
+				emit(string(c))
+			}
+			i++
+			continue
+		}
+		if strings.HasPrefix(src[i:], "<!--") {
+			if end := strings.Index(src[i+4:], "-->"); end >= 0 {
+				i += 4 + end + 3
+			} else {
+				i = n
+			}
+			continue
+		}
+		name, attrs, closing, next := parseTag(src, i)
+		if next < 0 {
+			// Lone '<' with no closing '>': treat as literal text.
+			if skipUntil == "" {
+				emit("<")
+			}
+			i++
+			continue
+		}
+		i = next
+		if skipUntil != "" {
+			if closing && name == skipUntil {
+				skipUntil = ""
+			}
+			continue
+		}
+		switch {
+		case name == "style" || name == "script":
+			if !closing {
+				skipUntil = name
+			}
+		case name == "br":
+			emit("\n")
+		case name == "a":
+			if closing {
+				if inAnchor {
+					closeAnchor()
+				}
+			} else {
+				if inAnchor {
+					closeAnchor() // unclosed previous anchor; flush
+				}
+				href := attrValue(attrs, "href")
+				if strings.HasPrefix(href, "http://") || strings.HasPrefix(href, "https://") || strings.HasPrefix(href, "mailto:") {
+					anchorHref = href
+				}
+				inAnchor = true
+			}
+		case name == "li":
+			// Open supplies both the break and the bullet; close adds
+			// nothing so consecutive items stay on adjacent lines.
+			if !closing {
+				emit("\n- ")
+			}
+		case blockTags[name]:
+			emit("\n")
+		}
+	}
+	if inAnchor {
+		closeAnchor()
+	}
+	return normalizeWhitespace(html.UnescapeString(out.String()))
+}
+
+var blockTags = map[string]bool{
+	"p": true, "div": true, "section": true, "article": true,
+	"header": true, "footer": true, "main": true, "aside": true,
+	"h1": true, "h2": true, "h3": true, "h4": true, "h5": true, "h6": true,
+	"ul": true, "ol": true, "li": true, "table": true, "tr": true,
+	"blockquote": true, "pre": true, "hr": true, "figure": true,
+	"figcaption": true, "form": true, "fieldset": true, "address": true,
+}
+
+// parseTag reads a tag starting at src[i] == '<'. Returns the lowercased
+// tag name, the raw attribute substring, whether it is a closing tag, and
+// the index just past the '>' — or next == -1 when no '>' terminates the
+// tag. The scan respects single- and double-quoted attribute values so a
+// '>' inside a quoted href does not end the tag.
+func parseTag(src string, i int) (name, attrs string, closing bool, next int) {
+	j := i + 1
+	n := len(src)
+	if j < n && src[j] == '/' {
+		closing = true
+		j++
+	}
+	// HTML5 tokenizer rule: a tag open requires an ASCII letter (or '!'
+	// for doctype/CDATA) after '<'; anything else means the '<' is
+	// literal text, not markup. Without this, "1 < 2" would swallow
+	// everything up to the next unrelated '>'.
+	if j >= n || !isTagStart(src[j]) {
+		return "", "", false, -1
+	}
+	nameStart := j
+	for j < n && (isAlnum(src[j]) || src[j] == '!') {
+		j++
+	}
+	name = strings.ToLower(src[nameStart:j])
+	attrStart := j
+	var quote byte
+	for j < n {
+		c := src[j]
+		if quote != 0 {
+			if c == quote {
+				quote = 0
+			}
+		} else if c == '"' || c == '\'' {
+			quote = c
+		} else if c == '>' {
+			return name, src[attrStart:j], closing, j + 1
+		}
+		j++
+	}
+	return "", "", false, -1
+}
+
+func isTagStart(c byte) bool {
+	return c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c == '!'
+}
+
+func isAlnum(c byte) bool {
+	return c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9'
+}
+
+// attrValue extracts a named attribute's value from a raw attribute
+// substring, handling quoted and unquoted forms. Case-insensitive on the
+// attribute name. Returns "" when absent.
+func attrValue(attrs, name string) string {
+	lower := strings.ToLower(attrs)
+	idx := 0
+	for {
+		pos := strings.Index(lower[idx:], name)
+		if pos < 0 {
+			return ""
+		}
+		pos += idx
+		// Must be a word boundary followed by '='.
+		if pos > 0 && isAlnum(lower[pos-1]) {
+			idx = pos + len(name)
+			continue
+		}
+		rest := pos + len(name)
+		for rest < len(attrs) && (attrs[rest] == ' ' || attrs[rest] == '\t' || attrs[rest] == '\n' || attrs[rest] == '\r') {
+			rest++
+		}
+		if rest >= len(attrs) || attrs[rest] != '=' {
+			idx = pos + len(name)
+			continue
+		}
+		rest++
+		for rest < len(attrs) && (attrs[rest] == ' ' || attrs[rest] == '\t' || attrs[rest] == '\n' || attrs[rest] == '\r') {
+			rest++
+		}
+		if rest >= len(attrs) {
+			return ""
+		}
+		if q := attrs[rest]; q == '"' || q == '\'' {
+			end := strings.IndexByte(attrs[rest+1:], q)
+			if end < 0 {
+				return attrs[rest+1:]
+			}
+			return attrs[rest+1 : rest+1+end]
+		}
+		end := rest
+		for end < len(attrs) && attrs[end] != ' ' && attrs[end] != '\t' {
+			end++
+		}
+		return attrs[rest:end]
+	}
+}
+
+// normalizeWhitespace produces clean fallback text: single spaces within
+// lines, no trailing space, at most one blank line between paragraphs,
+// no leading/trailing blank lines.
+func normalizeWhitespace(s string) string {
+	s = strings.ReplaceAll(s, "\r\n", "\n")
+	s = strings.ReplaceAll(s, "\r", "\n")
+	lines := strings.Split(s, "\n")
+	var b strings.Builder
+	blankRun := 0
+	wrote := false
+	for _, line := range lines {
+		fields := strings.Fields(line)
+		if len(fields) == 0 {
+			blankRun++
+			continue
+		}
+		if wrote {
+			b.WriteByte('\n')
+			if blankRun > 0 {
+				b.WriteByte('\n')
+			}
+		}
+		blankRun = 0
+		b.WriteString(strings.Join(fields, " "))
+		wrote = true
+	}
+	return b.String()
+}
diff --git a/core/template/template.go b/core/template/template.go
index bedbb3a..322c544 100644
--- a/core/template/template.go
+++ b/core/template/template.go
@@ -23,6 +23,9 @@ package template
 import (
 	"bytes"
 	"fmt"
+	"html"
+	htmltemplate "html/template"
+	"io"
 	"os"
 	"sort"
 	"strings"
@@ -32,9 +35,16 @@ import (
 
 // Renderer holds parsed subject and body templates and the named-fields
 // set used to compute the passthrough block.
+//
+// A Renderer is either text-mode (NewRenderer; body renders via
+// text/template — v1.x behavior) or HTML-mode (NewHTMLRenderer; body
+// renders via html/template with contextual auto-escaping per ADR-19,
+// plus a plain-text fallback part per FR72).
 type Renderer struct {
 	subject     *template.Template
-	body        *template.Template
+	body        *template.Template     // text mode
+	htmlBody    *htmltemplate.Template // html mode
+	textBody    *template.Template     // html mode: optional explicit fallback
 	namedFields map[string]bool
 }
 
@@ -86,16 +96,90 @@ func NewRenderer(subject, body string, reservedNames []string) (*Renderer, error
 	}, nil
 }
 
+// NewHTMLRenderer parses templates for a body_format = "html" endpoint
+// (FR71, ADR-19). The body renders through html/template: the template
+// author's own markup renders as HTML while every interpolated value is
+// contextually escaped, making submitter input inert by construction.
+//
+// `textBody` is the optional explicit plain-text fallback template
+// (FR72); empty means the text part is auto-derived from the rendered
+// HTML at render time. Both body and textBody use the same
+// inline-or-file heuristic as NewRenderer. The subject always renders
+// as text — it is a header, not markup.
+func NewHTMLRenderer(subject, body, textBody string, reservedNames []string) (*Renderer, error) {
+	bodySrc, err := loadBodyTemplate(body)
+	if err != nil {
+		return nil, err
+	}
+
+	subjTpl, err := template.New("subject").Option("missingkey=zero").Parse(subject)
+	if err != nil {
+		return nil, fmt.Errorf("parse subject template: %w", err)
+	}
+	htmlTpl, err := htmltemplate.New("body").Option("missingkey=zero").Parse(bodySrc)
+	if err != nil {
+		return nil, fmt.Errorf("parse html body template: %w", err)
+	}
+	// html/template defers escape analysis to the first Execute. Force it
+	// now with empty data so structurally-unescapable markup surfaces as
+	// a config-load error, not a runtime 500 on the first submission.
+	if err := htmlTpl.Execute(io.Discard, map[string]string{}); err != nil {
+		return nil, fmt.Errorf("html body template: %w", err)
+	}
+
+	var textTpl *template.Template
+	if textBody != "" {
+		src, lerr := loadBodyTemplate(textBody)
+		if lerr != nil {
+			return nil, fmt.Errorf("text_body: %w", lerr)
+		}
+		textTpl, err = template.New("text_body").Option("missingkey=zero").Parse(src)
+		if err != nil {
+			return nil, fmt.Errorf("parse text_body template: %w", err)
+		}
+	}
+
+	named := make(map[string]bool, len(reservedNames)+8)
+	for _, n := range reservedNames {
+		if n != "" {
+			named[n] = true
+		}
+	}
+	collectFieldNames(subjTpl.Root, named)
+	if htmlTpl.Tree != nil {
+		collectFieldNames(htmlTpl.Tree.Root, named)
+	}
+	if textTpl != nil {
+		collectFieldNames(textTpl.Root, named)
+	}
+
+	return &Renderer{
+		subject:     subjTpl,
+		htmlBody:    htmlTpl,
+		textBody:    textTpl,
+		namedFields: named,
+	}, nil
+}
+
+// HTML reports whether this renderer was built for an HTML endpoint.
+func (r *Renderer) HTML() bool {
+	return r.htmlBody != nil
+}
+
 // loadBodyTemplate returns the body source. Inline-vs-file detection:
 //
 //  1. Contains `{{` → inline (clearly templated)
-//  2. Else if body resolves to an existing file → read it
-//  3. Else if body looks like a path (contains `/`) → error (typo'd path
+//  2. Contains both `<` and `>` → inline (markup-shaped; added for v2.0
+//     HTML bodies, where static HTML like "<p>Thanks!</p>" has no
+//     template vars but its closing tags contain `/` — no real
+//     filesystem path is markup-shaped)
+//  3. Else if body resolves to an existing file → read it
+//  4. Else if body looks like a path (contains `/`) → error (typo'd path
 //     should be loud, not silently reinterpreted as inline)
-//  4. Else → inline literal (allows simple no-template bodies like "Thanks")
+//  5. Else → inline literal (allows simple no-template bodies like "Thanks")
 //
-// Architecture doc Open Q3 / spec heuristic, with an extension for the
-// no-template-vars case so operators don't have to add a sentinel `{{}}`.
+// Architecture doc Open Q3 / spec heuristic, with extensions for the
+// no-template-vars cases so operators don't have to add a sentinel `{{}}`.
 func loadBodyTemplate(body string) (string, error) {
 	if body == "" {
 		return "", fmt.Errorf("body is empty")
@@ -103,6 +187,9 @@ func loadBodyTemplate(body string) (string, error) {
 	if strings.Contains(body, "{{") {
 		return body, nil
 	}
+	if strings.Contains(body, "<") && strings.Contains(body, ">") {
+		return body, nil
+	}
 	if info, err := os.Stat(body); err == nil && !info.IsDir() {
 		raw, err := os.ReadFile(body)
 		if err != nil {
@@ -223,28 +310,93 @@ func (r *Renderer) RenderBody(form map[string][]string) (string, error) {
 	if err := r.body.Execute(&buf, data); err != nil {
 		return "", fmt.Errorf("render body: %w", err)
 	}
+	return appendExtrasText(buf.String(), r.extraFields(form)), nil
+}
 
-	extras := r.extraFields(form)
-	if len(extras) == 0 {
-		return buf.String(), nil
+// RenderBodyHTML executes the HTML body template and produces both
+// multipart parts (FR72): the final HTML and its plain-text
+// alternative. The FR13 custom-fields block appears in both parts
+// (FR73) — an escaped list section in the HTML, the classic plain block
+// in the text. The text part comes from the explicit text_body template
+// when configured, otherwise it is derived from the final HTML (so the
+// derived part includes the extras block automatically).
+func (r *Renderer) RenderBodyHTML(form map[string][]string) (htmlOut, textOut string, err error) {
+	data := flattenForm(form)
+	var buf bytes.Buffer
+	if err := r.htmlBody.Execute(&buf, data); err != nil {
+		return "", "", fmt.Errorf("render html body: %w", err)
 	}
+	extras := r.extraFields(form)
+	htmlOut = appendExtrasHTML(buf.String(), extras)
 
-	keys := make([]string, 0, len(extras))
-	for k := range extras {
-		keys = append(keys, k)
+	if r.textBody != nil {
+		var tbuf bytes.Buffer
+		if err := r.textBody.Execute(&tbuf, data); err != nil {
+			return "", "", fmt.Errorf("render text_body: %w", err)
+		}
+		textOut = appendExtrasText(tbuf.String(), extras)
+	} else {
+		textOut = HTMLToText(htmlOut)
 	}
-	sort.Strings(keys)
+	return htmlOut, textOut, nil
+}
 
-	out := buf.String()
+// appendExtrasText appends the FR13 block in its v1.x plain-text shape.
+//
+// Block format:
+//
+//	[rendered body]
+//
+//	Additional fields:
+//	  alpha: ...
+//	  bravo: ...
+func appendExtrasText(out string, extras map[string]string) string {
+	if len(extras) == 0 {
+		return out
+	}
 	// Ensure exactly one trailing newline before the block.
 	if !strings.HasSuffix(out, "\n") {
 		out += "\n"
 	}
 	out += "\nAdditional fields:\n"
-	for _, k := range keys {
+	for _, k := range sortedKeys(extras) {
 		out += fmt.Sprintf("  %s: %s\n", k, extras[k])
 	}
-	return out, nil
+	return out
+}
+
+// appendExtrasHTML appends the FR13 block as an escaped HTML section
+// (FR73). Keys and values pass through html.EscapeString — the block
+// is assembled outside the auto-escaping template, so it escapes
+// explicitly.
+func appendExtrasHTML(out string, extras map[string]string) string {
+	if len(extras) == 0 {
+		return out
+	}
+	var b strings.Builder
+	b.WriteString(out)
+	if !strings.HasSuffix(out, "\n") {
+		b.WriteByte('\n')
+	}
+	b.WriteString("<hr>\n<p>Additional fields:</p>\n<ul>\n")
+	for _, k := range sortedKeys(extras) {
+		b.WriteString("  <li><strong>")
+		b.WriteString(html.EscapeString(k))
+		b.WriteString(":</strong> ")
+		b.WriteString(html.EscapeString(extras[k]))
+		b.WriteString("</li>\n")
+	}
+	b.WriteString("</ul>\n")
+	return b.String()
+}
+
+func sortedKeys(m map[string]string) []string {
+	keys := make([]string, 0, len(m))
+	for k := range m {
+		keys = append(keys, k)
+	}
+	sort.Strings(keys)
+	return keys
 }
 
 // extraFields returns form entries whose keys are not in the named set.
diff --git a/core/transport/mailgun.go b/core/transport/mailgun.go
index 7638875..b83b217 100644
--- a/core/transport/mailgun.go
+++ b/core/transport/mailgun.go
@@ -6,8 +6,10 @@ import (
 	"encoding/json"
 	"fmt"
 	"io"
+	"mime"
 	"mime/multipart"
 	"net/http"
+	"net/textproto"
 	"time"
 )
 
@@ -120,6 +122,30 @@ func (m *MailgunTransport) Send(ctx context.Context, msg Message) (SendResult, e
 	if err := mw.WriteField("text", msg.BodyText); err != nil {
 		return SendResult{}, &TransportError{Class: ErrTerminal, Cause: err, Message: "encode mailgun text"}
 	}
+	if msg.BodyHTML != "" {
+		if err := mw.WriteField("html", msg.BodyHTML); err != nil {
+			return SendResult{}, &TransportError{Class: ErrTerminal, Cause: err, Message: "encode mailgun html"}
+		}
+	}
+	// Attachments ride as repeated `attachment` file parts (FR92). The
+	// part header is built via mime.FormatMediaType — parameter values
+	// (the submitter-influenced filename) are quoted/encoded
+	// structurally, never concatenated raw (NFR1).
+	for _, a := range msg.Attachments {
+		hdr := textproto.MIMEHeader{}
+		hdr.Set("Content-Disposition", mime.FormatMediaType("form-data", map[string]string{
+			"name":     "attachment",
+			"filename": a.Filename,
+		}))
+		hdr.Set("Content-Type", a.ContentType)
+		part, err := mw.CreatePart(hdr)
+		if err != nil {
+			return SendResult{}, &TransportError{Class: ErrTerminal, Cause: err, Message: "encode mailgun attachment"}
+		}
+		if _, err := part.Write(a.Data); err != nil {
+			return SendResult{}, &TransportError{Class: ErrTerminal, Cause: err, Message: "encode mailgun attachment"}
+		}
+	}
 	if err := mw.Close(); err != nil {
 		return SendResult{}, &TransportError{Class: ErrTerminal, Cause: err, Message: "close mailgun multipart"}
 	}
@@ -141,7 +167,7 @@ func (m *MailgunTransport) Send(ctx context.Context, msg Message) (SendResult, e
 			Message: "mailgun request failed",
 		}
 	}
-	defer resp.Body.Close()
+	defer func() { _ = resp.Body.Close() }()
 
 	respBody, _ := io.ReadAll(io.LimitReader(resp.Body, mailgunResponseSizeLimit))
 
diff --git a/core/transport/postmark.go b/core/transport/postmark.go
index 93c543a..48f265e 100644
--- a/core/transport/postmark.go
+++ b/core/transport/postmark.go
@@ -3,6 +3,7 @@ package transport
 import (
 	"bytes"
 	"context"
+	"encoding/base64"
 	"encoding/json"
 	"fmt"
 	"io"
@@ -79,11 +80,19 @@ func NewPostmarkTransport(apiKey, baseURL string) *PostmarkTransport {
 // NFR1 implications before adding (especially anything that might let
 // callers smuggle structural data, e.g., a Headers []map field).
 type postmarkRequest struct {
-	From     string `json:"From"`
-	To       string `json:"To"`
-	ReplyTo  string `json:"ReplyTo,omitempty"`
-	Subject  string `json:"Subject"`
-	TextBody string `json:"TextBody"`
+	From        string               `json:"From"`
+	To          string               `json:"To"`
+	ReplyTo     string               `json:"ReplyTo,omitempty"`
+	Subject     string               `json:"Subject"`
+	TextBody    string               `json:"TextBody"`
+	HtmlBody    string               `json:"HtmlBody,omitempty"`
+	Attachments []postmarkAttachment `json:"Attachments,omitempty"`
+}
+
+type postmarkAttachment struct {
+	Name        string `json:"Name"`
+	Content     string `json:"Content"` // base64
+	ContentType string `json:"ContentType"`
 }
 
 // postmarkResponse captures the fields we read from Postmark's JSON reply.
@@ -111,6 +120,14 @@ func (p *PostmarkTransport) Send(ctx context.Context, msg Message) (SendResult,
 		ReplyTo:  msg.ReplyTo,
 		Subject:  msg.Subject,
 		TextBody: msg.BodyText,
+		HtmlBody: msg.BodyHTML,
+	}
+	for _, a := range msg.Attachments {
+		body.Attachments = append(body.Attachments, postmarkAttachment{
+			Name:        a.Filename,
+			Content:     base64.StdEncoding.EncodeToString(a.Data),
+			ContentType: a.ContentType,
+		})
 	}
 	buf, err := json.Marshal(body)
 	if err != nil {
@@ -145,7 +162,7 @@ func (p *PostmarkTransport) Send(ctx context.Context, msg Message) (SendResult,
 			Message: "postmark request failed",
 		}
 	}
-	defer resp.Body.Close()
+	defer func() { _ = resp.Body.Close() }()
 
 	respBody, _ := io.ReadAll(io.LimitReader(resp.Body, postmarkResponseSizeLimit))
 
diff --git a/core/transport/resend.go b/core/transport/resend.go
index 41a0ed5..9216ba4 100644
--- a/core/transport/resend.go
+++ b/core/transport/resend.go
@@ -3,6 +3,7 @@ package transport
 import (
 	"bytes"
 	"context"
+	"encoding/base64"
 	"encoding/json"
 	"fmt"
 	"io"
@@ -71,6 +72,15 @@ type resendRequest struct {
 	ReplyTo string   `json:"reply_to,omitempty"`
 	Subject string   `json:"subject"`
 	Text    string   `json:"text"`
+	HTML    string   `json:"html,omitempty"`
+
+	Attachments []resendAttachment `json:"attachments,omitempty"`
+}
+
+type resendAttachment struct {
+	Filename    string `json:"filename"`
+	Content     string `json:"content"` // base64
+	ContentType string `json:"content_type,omitempty"`
 }
 
 // resendSuccessResponse is the 200 OK body shape. Only the message ID
@@ -103,6 +113,14 @@ func (r *ResendTransport) Send(ctx context.Context, msg Message) (SendResult, er
 		ReplyTo: msg.ReplyTo,
 		Subject: msg.Subject,
 		Text:    msg.BodyText,
+		HTML:    msg.BodyHTML,
+	}
+	for _, a := range msg.Attachments {
+		body.Attachments = append(body.Attachments, resendAttachment{
+			Filename:    a.Filename,
+			Content:     base64.StdEncoding.EncodeToString(a.Data),
+			ContentType: a.ContentType,
+		})
 	}
 	buf, err := json.Marshal(body)
 	if err != nil {
@@ -133,7 +151,7 @@ func (r *ResendTransport) Send(ctx context.Context, msg Message) (SendResult, er
 			Message: "resend request failed",
 		}
 	}
-	defer resp.Body.Close()
+	defer func() { _ = resp.Body.Close() }()
 
 	respBody, _ := io.ReadAll(io.LimitReader(resp.Body, resendResponseSizeLimit))
 
diff --git a/core/transport/retry.go b/core/transport/retry.go
new file mode 100644
index 0000000..83e1bae
--- /dev/null
+++ b/core/transport/retry.go
@@ -0,0 +1,99 @@
+package transport
+
+import (
+	"context"
+	"errors"
+	"log/slog"
+	"time"
+)
+
+// Retry timing — declared as vars so tests can override without
+// waiting full real-time delays. Production never mutates these.
+//
+// The policy lived in core/gateway through v1.0, which made FR19-22
+// silently HTTP-only: the SMTP session called Send directly, so a
+// transient provider error got one retry on the HTTP path but an
+// immediate 451 on the SMTP path. Moving the policy here makes ADR-12's
+// "the egress side (Transport, retry policy, structured logging) is
+// ingress-agnostic" claim true, and is the seam the v2 async queue
+// wraps per ADR-5 (issue #59).
+var (
+	// TransientRetryDelay is how long SendWithRetry waits before
+	// retrying a transient transport failure (FR19).
+	TransientRetryDelay = 1 * time.Second
+
+	// RateLimitedRetryDelay is how long SendWithRetry waits before
+	// retrying a 429 from the upstream provider (FR20). Longer than
+	// transient because the upstream is asking us to slow down.
+	RateLimitedRetryDelay = 5 * time.Second
+)
+
+// SendWithRetry implements the FR19-22 retry policy:
+//
+//   - On *TransportError with class ErrTransient: wait 1s, retry once.
+//   - On *TransportError with class ErrRateLimited: wait 5s, retry once.
+//   - On any class ErrTerminal (or non-TransportError): no retry.
+//   - The provided ctx carries the caller's hard timeout (FR22);
+//     if it expires during the backoff, the second attempt is skipped.
+//
+// Returns the transport result and nil on success, or a zero result and the
+// most recent TransportError on failure.
+func SendWithRetry(ctx context.Context, t Transport, msg Message, logger *slog.Logger) (SendResult, error) {
+	result, err := t.Send(ctx, msg)
+	if err == nil {
+		return result, nil
+	}
+
+	var te *TransportError
+	if !errors.As(err, &te) {
+		// Non-TransportError — caller contract violation; treat as terminal.
+		return SendResult{}, err
+	}
+
+	var delay time.Duration
+	switch te.Class {
+	case ErrTransient:
+		delay = TransientRetryDelay
+	case ErrRateLimited:
+		delay = RateLimitedRetryDelay
+	default:
+		// ErrTerminal, ErrUnknown — no retry.
+		return SendResult{}, err
+	}
+
+	logger.Info("send_retry_scheduled",
+		slog.String("class", te.Class.String()),
+		slog.Int("status", te.Status),
+		slog.Duration("delay", delay),
+	)
+
+	select {
+	case <-ctx.Done():
+		// Hit the hard timeout before we could retry. Surface the
+		// original error.
+		return SendResult{}, err
+	case <-time.After(delay):
+	}
+
+	retryResult, retryErr := t.Send(ctx, msg)
+	if retryErr == nil {
+		logger.Info("send_retry_succeeded")
+		return retryResult, nil
+	}
+	logger.Info("send_retry_failed",
+		slog.String("error", retryErr.Error()),
+	)
+	return SendResult{}, retryErr
+}
+
+// IsRetryable reports whether err carries a transient or rate-limited
+// classification — the classes eligible for another attempt (FR19-22)
+// and for the v2.0 background queue (FR78). Bare non-TransportError
+// values are not retryable (contract bug; treated terminal).
+func IsRetryable(err error) bool {
+	var terr *TransportError
+	if !errors.As(err, &terr) {
+		return false
+	}
+	return terr.Class == ErrTransient || terr.Class == ErrRateLimited
+}
diff --git a/core/transport/ses.go b/core/transport/ses.go
index c8c0ad5..1888bf5 100644
--- a/core/transport/ses.go
+++ b/core/transport/ses.go
@@ -3,6 +3,7 @@ package transport
 import (
 	"bytes"
 	"context"
+	"encoding/base64"
 	"encoding/json"
 	"fmt"
 	"io"
@@ -25,10 +26,10 @@ import (
 // signature is opaque material, not user input.
 
 const (
-	sesServiceName        = "ses"
-	sesSendPath           = "/v2/email/outbound-emails"
-	sesRequestTimeout     = 5 * time.Second
-	sesResponseSizeLimit  = 64 * 1024
+	sesServiceName       = "ses"
+	sesSendPath          = "/v2/email/outbound-emails"
+	sesRequestTimeout    = 5 * time.Second
+	sesResponseSizeLimit = 64 * 1024
 )
 
 var sesHTTPClient = &http.Client{
@@ -87,8 +88,18 @@ type sesContent struct {
 }
 
 type sesSimple struct {
-	Subject sesContentField `json:"Subject"`
-	Body    sesBody         `json:"Body"`
+	Subject     sesContentField `json:"Subject"`
+	Body        sesBody         `json:"Body"`
+	Attachments []sesAttachment `json:"Attachments,omitempty"`
+}
+
+// sesAttachment is the SESv2 Simple-content attachment shape (added by
+// AWS to SendEmail in 2025; verified against the SESv2 API reference
+// during Story 17.3).
+type sesAttachment struct {
+	RawContent  string `json:"RawContent"` // base64
+	FileName    string `json:"FileName"`
+	ContentType string `json:"ContentType,omitempty"`
 }
 
 type sesContentField struct {
@@ -96,7 +107,8 @@ type sesContentField struct {
 }
 
 type sesBody struct {
-	Text sesContentField `json:"Text"`
+	Text sesContentField  `json:"Text"`
+	Html *sesContentField `json:"Html,omitempty"`
 }
 
 // sesSuccessResponse captures the SendEmail 200 body — only the
@@ -134,6 +146,16 @@ func (s *SESTransport) Send(ctx context.Context, msg Message) (SendResult, error
 			},
 		},
 	}
+	if msg.BodyHTML != "" {
+		payload.Content.Simple.Body.Html = &sesContentField{Data: msg.BodyHTML}
+	}
+	for _, a := range msg.Attachments {
+		payload.Content.Simple.Attachments = append(payload.Content.Simple.Attachments, sesAttachment{
+			RawContent:  base64.StdEncoding.EncodeToString(a.Data),
+			FileName:    a.Filename,
+			ContentType: a.ContentType,
+		})
+	}
 	if msg.ReplyTo != "" {
 		payload.ReplyToAddresses = []string{msg.ReplyTo}
 	}
@@ -159,7 +181,7 @@ func (s *SESTransport) Send(ctx context.Context, msg Message) (SendResult, error
 			Message: "ses request failed",
 		}
 	}
-	defer resp.Body.Close()
+	defer func() { _ = resp.Body.Close() }()
 
 	respBody, _ := io.ReadAll(io.LimitReader(resp.Body, sesResponseSizeLimit))
 
diff --git a/core/transport/smtpout.go b/core/transport/smtpout.go
index 1f67d77..ee33873 100644
--- a/core/transport/smtpout.go
+++ b/core/transport/smtpout.go
@@ -4,9 +4,11 @@ import (
 	"bytes"
 	"context"
 	"crypto/tls"
+	"encoding/base64"
 	"errors"
 	"fmt"
 	"mime"
+	"mime/multipart"
 	"net"
 	"net/mail"
 	"net/smtp"
@@ -53,6 +55,10 @@ type SMTPOutTransport struct {
 	Username string
 	Password string
 
+	// HelloHostname is announced in EHLO/HELO. Some relays require it to
+	// identify the client; the default is localhost for compatibility.
+	HelloHostname string
+
 	// RequireTLS gates whether STARTTLS is mandatory. Default true. When
 	// true and the server doesn't advertise STARTTLS, Send fails with
 	// ErrTerminal — a misconfiguration the operator must fix.
@@ -142,10 +148,14 @@ func (s *SMTPOutTransport) Send(ctx context.Context, msg Message) (SendResult, e
 	}
 	defer func() { _ = c.Close() }()
 
-	// EHLO/HELO — required before any other command. The hostname we
-	// announce is informational; "localhost" is conventional for
-	// outbound-relay clients.
-	if err := c.Hello("localhost"); err != nil {
+	// EHLO/HELO — required before any other command. Some relays use the
+	// announced hostname for client authorization; localhost remains the
+	// compatibility default when no hostname is configured.
+	helloHostname := s.HelloHostname
+	if helloHostname == "" {
+		helloHostname = "localhost"
+	}
+	if err := c.Hello(helloHostname); err != nil {
 		return SendResult{}, classifySMTPError(err, "smtp: EHLO failed")
 	}
 
@@ -265,6 +275,12 @@ func envelopeAddress(addr string) (string, error) {
 // buildRFC5322 constructs the message body sent in DATA. Headers use
 // CRLF line endings (RFC 5322); the body's line endings are converted
 // by textproto.DotWriter inside Data().
+//
+// Text-only messages keep the v1.x single-part wire format unchanged.
+// When BodyHTML is set (FR74), the body becomes multipart/alternative
+// with the text part first — RFC 2046 §5.1.4 orders parts by increasing
+// preference, so HTML-capable clients render the HTML part and
+// text-only clients fall back to the text part.
 func (s *SMTPOutTransport) buildRFC5322(msg Message) []byte {
 	var buf bytes.Buffer
 	writeHeader(&buf, "From", msg.From)
@@ -275,13 +291,98 @@ func (s *SMTPOutTransport) buildRFC5322(msg Message) []byte {
 	writeHeader(&buf, "Subject", encodeMIMESubject(msg.Subject))
 	writeHeader(&buf, "Date", s.now().UTC().Format(time.RFC1123Z))
 	writeHeader(&buf, "MIME-Version", "1.0")
-	writeHeader(&buf, "Content-Type", "text/plain; charset=\"utf-8\"")
-	writeHeader(&buf, "Content-Transfer-Encoding", "8bit")
+
+	if msg.BodyHTML == "" && len(msg.Attachments) == 0 {
+		writeHeader(&buf, "Content-Type", "text/plain; charset=\"utf-8\"")
+		writeHeader(&buf, "Content-Transfer-Encoding", "8bit")
+		buf.WriteString("\r\n")
+		buf.WriteString(msg.BodyText)
+		return buf.Bytes()
+	}
+
+	if len(msg.Attachments) == 0 {
+		// HTML, no files: multipart/alternative at the top level.
+		var parts bytes.Buffer
+		mw := multipart.NewWriter(&parts)
+		writeHeader(&buf, "Content-Type", `multipart/alternative; boundary="`+mw.Boundary()+`"`)
+		buf.WriteString("\r\n")
+		writeAlternativeParts(mw, msg)
+		_ = mw.Close()
+		buf.Write(parts.Bytes())
+		return buf.Bytes()
+	}
+
+	// Attachments present (FR92): multipart/mixed wraps the body — a
+	// plain text part, or a nested multipart/alternative for HTML —
+	// followed by one base64 part per file. All boundaries are
+	// generated by multipart.Writer, never content-derived.
+	var parts bytes.Buffer
+	mixed := multipart.NewWriter(&parts)
+	writeHeader(&buf, "Content-Type", `multipart/mixed; boundary="`+mixed.Boundary()+`"`)
 	buf.WriteString("\r\n")
-	buf.WriteString(msg.BodyText)
+
+	if msg.BodyHTML == "" {
+		textPart, _ := mixed.CreatePart(textproto.MIMEHeader{
+			"Content-Type":              {`text/plain; charset="utf-8"`},
+			"Content-Transfer-Encoding": {"8bit"},
+		})
+		_, _ = textPart.Write([]byte(msg.BodyText))
+	} else {
+		var altBuf bytes.Buffer
+		alt := multipart.NewWriter(&altBuf)
+		writeAlternativeParts(alt, msg)
+		_ = alt.Close()
+		altPart, _ := mixed.CreatePart(textproto.MIMEHeader{
+			"Content-Type": {`multipart/alternative; boundary="` + alt.Boundary() + `"`},
+		})
+		_, _ = altPart.Write(altBuf.Bytes())
+	}
+
+	for _, a := range msg.Attachments {
+		// Filename crosses only as a MIME parameter via FormatMediaType
+		// (structural quoting/encoding — NFR1); CR/LF are stripped
+		// defensively even though ingestion already sanitized.
+		name := strings.NewReplacer("\r", "", "\n", "").Replace(a.Filename)
+		part, _ := mixed.CreatePart(textproto.MIMEHeader{
+			"Content-Type":              {a.ContentType},
+			"Content-Disposition":       {mime.FormatMediaType("attachment", map[string]string{"filename": name})},
+			"Content-Transfer-Encoding": {"base64"},
+		})
+		_, _ = part.Write(wrapBase64(a.Data))
+	}
+	_ = mixed.Close()
+	buf.Write(parts.Bytes())
 	return buf.Bytes()
 }
 
+// writeAlternativeParts emits the text and HTML parts in RFC 2046
+// §5.1.4 order (increasing preference).
+func writeAlternativeParts(mw *multipart.Writer, msg Message) {
+	textPart, _ := mw.CreatePart(textproto.MIMEHeader{
+		"Content-Type":              {`text/plain; charset="utf-8"`},
+		"Content-Transfer-Encoding": {"8bit"},
+	})
+	_, _ = textPart.Write([]byte(msg.BodyText))
+	htmlPart, _ := mw.CreatePart(textproto.MIMEHeader{
+		"Content-Type":              {`text/html; charset="utf-8"`},
+		"Content-Transfer-Encoding": {"8bit"},
+	})
+	_, _ = htmlPart.Write([]byte(msg.BodyHTML))
+}
+
+// wrapBase64 encodes data with RFC 2045 76-column line wrapping.
+func wrapBase64(data []byte) []byte {
+	enc := base64.StdEncoding.EncodeToString(data)
+	var out bytes.Buffer
+	for len(enc) > 76 {
+		out.WriteString(enc[:76])
+		out.WriteString("\r\n")
+		enc = enc[76:]
+	}
+	out.WriteString(enc)
+	return out.Bytes()
+}
+
 // writeHeader writes a single `Name: Value\r\n` header line. Caller has
 // already CRLF-validated the value (validateNoHeaderCRLF).
 func writeHeader(buf *bytes.Buffer, name, value string) {
@@ -375,6 +476,12 @@ func validateSMTPOutSettings(settings map[string]any) error {
 	if password, ok := settings["password"].(string); !ok || password == "" {
 		return fmt.Errorf("smtp transport requires settings.password")
 	}
+	if helloHostnameRaw, exists := settings["hello_hostname"]; exists {
+		helloHostname, ok := helloHostnameRaw.(string)
+		if !ok || helloHostname == "" || strings.ContainsAny(helloHostname, " \t\r\n\v\f") {
+			return fmt.Errorf("smtp transport settings.hello_hostname must be a non-empty string with no whitespace")
+		}
+	}
 	return nil
 }
 
@@ -383,6 +490,7 @@ func buildSMTPOutFromSettings(settings map[string]any) (Transport, error) {
 	port, _ := coerceInt(settings["port"])
 	username, _ := settings["username"].(string)
 	password, _ := settings["password"].(string)
+	helloHostname, _ := settings["hello_hostname"].(string)
 	requireTLS := true
 	if v, ok := settings["require_tls"].(bool); ok {
 		requireTLS = v
@@ -395,6 +503,7 @@ func buildSMTPOutFromSettings(settings map[string]any) (Transport, error) {
 		return nil, fmt.Errorf("smtp: host, port, username, password all required")
 	}
 	tp := NewSMTPOutTransport(host, port, username, password, requireTLS)
+	tp.HelloHostname = helloHostname
 	tp.TLSInsecureSkipVerify = insecureSkipVerify
 	return tp, nil
 }
diff --git a/core/transport/transport.go b/core/transport/transport.go
index 1f6233b..9aac934 100644
--- a/core/transport/transport.go
+++ b/core/transport/transport.go
@@ -14,14 +14,43 @@ import (
 // header construction through library APIs that escape headers properly,
 // submitter-controlled content cannot smuggle headers into outbound mail.
 //
-// BodyHTML is intentionally absent in v1.0; markdown/HTML body support is
-// deferred to v2.
+// BodyHTML is set only for endpoints configured with body_format = "html"
+// (FR71). When non-empty, BodyText carries the plain-text alternative —
+// transports send both as a multipart pair. BodyText is never empty on an
+// HTML send: the renderer auto-derives it when no explicit text_body
+// template is configured (FR72).
 type Message struct {
 	From     string
 	To       []string
 	ReplyTo  string
 	Subject  string
 	BodyText string
+	BodyHTML string
+
+	// SubmissionID and Fields cross the boundary for structured sinks
+	// (ADR-24 amending ADR-12; FR89). SubmissionID is Posthorn's
+	// submission UUID — set by both ingresses and the retry worker so
+	// at-least-once replays carry a stable dedup key. Fields is the raw
+	// submitted key/values, populated by HTTP ingresses and nil from the
+	// SMTP listener. Mail transports MUST ignore both, and neither may
+	// ever be interpolated into any header at any layer (NFR1).
+	SubmissionID string
+	Fields       map[string][]string
+
+	// Attachments carries files accepted by an opt-in
+	// [endpoints.attachments] endpoint (FR90-FR92, ADR-25). ContentType
+	// is the SNIFFED type of Data — enforcement and outbound declaration
+	// both use it; the client-declared type never crosses this boundary.
+	// Filenames are structured API/MIME parameter values only, never
+	// header-line material (NFR1).
+	Attachments []Attachment
+}
+
+// Attachment is one file crossing to a transport.
+type Attachment struct {
+	Filename    string
+	ContentType string
+	Data        []byte
 }
 
 // SendResult is the per-call metadata returned from a successful Send.
diff --git a/core/transport/webhook.go b/core/transport/webhook.go
new file mode 100644
index 0000000..4b61308
--- /dev/null
+++ b/core/transport/webhook.go
@@ -0,0 +1,220 @@
+package transport
+
+import (
+	"bytes"
+	"context"
+	"crypto/hmac"
+	"crypto/sha256"
+	"encoding/hex"
+	"encoding/json"
+	"fmt"
+	"io"
+	"net/http"
+	"net/textproto"
+	"net/url"
+	"time"
+)
+
+// Webhook transport (FR88, v2.0): the sixth transport delivers a
+// submission as a signed JSON POST instead of an email — the
+// integration seam generalized to a non-mail sink (Slack bridges,
+// ticketing systems, analytics pipelines).
+//
+// This is the transport ADR-24 widened the Message boundary for: the
+// payload carries the raw submitted Fields and the SubmissionID, which
+// rendered bodies alone cannot provide.
+//
+// NFR1 enforcement: every submitter-controlled value reaches the
+// receiver inside json.Marshal of a typed struct — body data, never
+// headers. Operator-defined static headers are validated at parse time
+// and are config, not submitter input.
+
+const (
+	// WebhookSignatureHeader carries "sha256=<hex>" — the HMAC-SHA256 of
+	// the exact request body under the configured secret. The same
+	// scheme as lifecycle-event forwarding, so receivers implement one
+	// verifier.
+	WebhookSignatureHeader = "X-Posthorn-Signature"
+
+	webhookRequestTimeout    = 5 * time.Second
+	webhookResponseSizeLimit = 64 * 1024
+)
+
+var webhookHTTPClient = &http.Client{
+	Timeout: webhookRequestTimeout,
+}
+
+// WebhookTransport implements Transport against an operator-configured
+// HTTP receiver.
+type WebhookTransport struct {
+	// URL is the receiver endpoint.
+	URL string
+
+	// Secret signs every request body. Never logged (NFR3/NFR29).
+	Secret string
+
+	// Headers are operator-defined static headers added to every
+	// request (auth tokens for the receiver, routing labels). Reserved
+	// headers are rejected at config-parse time.
+	Headers map[string]string
+}
+
+// NewWebhookTransport constructs a transport.
+func NewWebhookTransport(rawURL, secret string, headers map[string]string) *WebhookTransport {
+	return &WebhookTransport{URL: rawURL, Secret: secret, Headers: headers}
+}
+
+// webhookPayload is the JSON body POSTed to the receiver (FR88).
+//
+// SECURITY: adding a field here is a security-relevant change — the set
+// of fields defines what submitter-controlled data leaves Posthorn.
+type webhookPayload struct {
+	SubmissionID string              `json:"submission_id"`
+	From         string              `json:"from"`
+	To           []string            `json:"to"`
+	ReplyTo      string              `json:"reply_to,omitempty"`
+	Subject      string              `json:"subject"`
+	BodyText     string              `json:"body_text"`
+	BodyHTML     string              `json:"body_html,omitempty"`
+	Fields       map[string][]string `json:"fields,omitempty"`
+}
+
+// Send implements Transport.
+//
+// Status code mapping (FR19-22 parallel to the mail transports):
+//
+//	2xx        → success
+//	429        → ErrRateLimited
+//	5xx        → ErrTransient
+//	4xx (other)→ ErrTerminal
+//	network/timeout/ctx → ErrTransient (caller will retry once)
+func (t *WebhookTransport) Send(ctx context.Context, msg Message) (SendResult, error) {
+	payload := webhookPayload{
+		SubmissionID: msg.SubmissionID,
+		From:         msg.From,
+		To:           msg.To,
+		ReplyTo:      msg.ReplyTo,
+		Subject:      msg.Subject,
+		BodyText:     msg.BodyText,
+		BodyHTML:     msg.BodyHTML,
+		Fields:       msg.Fields,
+	}
+	body, err := json.Marshal(payload)
+	if err != nil {
+		return SendResult{}, &TransportError{Class: ErrTerminal, Cause: err, Message: "encode webhook payload"}
+	}
+
+	req, err := http.NewRequestWithContext(ctx, http.MethodPost, t.URL, bytes.NewReader(body))
+	if err != nil {
+		return SendResult{}, &TransportError{Class: ErrTerminal, Cause: err, Message: "build webhook request"}
+	}
+	req.Header.Set("Content-Type", "application/json")
+	for k, v := range t.Headers {
+		req.Header.Set(k, v)
+	}
+	// Signature last so a stray custom header can never displace it.
+	mac := hmac.New(sha256.New, []byte(t.Secret))
+	mac.Write(body)
+	req.Header.Set(WebhookSignatureHeader, "sha256="+hex.EncodeToString(mac.Sum(nil)))
+
+	resp, err := webhookHTTPClient.Do(req)
+	if err != nil {
+		return SendResult{}, &TransportError{
+			Class:   ErrTransient,
+			Cause:   err,
+			Message: "webhook request failed",
+		}
+	}
+	defer func() { _ = resp.Body.Close() }()
+	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, webhookResponseSizeLimit))
+
+	switch {
+	case resp.StatusCode >= 200 && resp.StatusCode < 300:
+		// Receivers have no message-ID convention; the submission ID
+		// already identifies the delivery.
+		return SendResult{}, nil
+	case resp.StatusCode == http.StatusTooManyRequests:
+		return SendResult{}, &TransportError{
+			Class:   ErrRateLimited,
+			Status:  resp.StatusCode,
+			Message: "webhook receiver rate limit",
+		}
+	case resp.StatusCode >= 500:
+		return SendResult{}, &TransportError{
+			Class:   ErrTransient,
+			Status:  resp.StatusCode,
+			Message: "webhook receiver server error",
+		}
+	default:
+		return SendResult{}, &TransportError{
+			Class:   ErrTerminal,
+			Status:  resp.StatusCode,
+			Message: "webhook receiver rejected request",
+		}
+	}
+}
+
+var _ Transport = (*WebhookTransport)(nil)
+
+// reservedWebhookHeaders cannot be overridden by operator config: the
+// signature is the integrity guarantee and the content type is the
+// payload contract.
+var reservedWebhookHeaders = map[string]bool{
+	textproto.CanonicalMIMEHeaderKey(WebhookSignatureHeader): true,
+	"Content-Type": true,
+}
+
+// Registry registration.
+func init() {
+	Register(Registration{
+		Type:     "webhook",
+		Validate: validateWebhookSettings,
+		Build:    buildWebhookFromSettings,
+	})
+}
+
+func validateWebhookSettings(settings map[string]any) error {
+	rawURL, ok := settings["url"].(string)
+	if !ok || rawURL == "" {
+		return fmt.Errorf("webhook transport requires settings.url")
+	}
+	u, err := url.Parse(rawURL)
+	if err != nil || (u.Scheme != "http" && u.Scheme != "https") || u.Host == "" {
+		return fmt.Errorf("webhook transport url must be an absolute http(s) URL, got %q", rawURL)
+	}
+	secret, ok := settings["secret"].(string)
+	if !ok || len(secret) < 16 {
+		return fmt.Errorf("webhook transport requires settings.secret of at least 16 bytes")
+	}
+	if raw, present := settings["headers"]; present {
+		headers, ok := raw.(map[string]any)
+		if !ok {
+			return fmt.Errorf("webhook transport settings.headers must be a table of string values")
+		}
+		for k, v := range headers {
+			if _, ok := v.(string); !ok {
+				return fmt.Errorf("webhook transport settings.headers[%q] must be a string", k)
+			}
+			if reservedWebhookHeaders[textproto.CanonicalMIMEHeaderKey(k)] {
+				return fmt.Errorf("webhook transport settings.headers[%q] is reserved", k)
+			}
+		}
+	}
+	return nil
+}
+
+func buildWebhookFromSettings(settings map[string]any) (Transport, error) {
+	if err := validateWebhookSettings(settings); err != nil {
+		return nil, err
+	}
+	rawURL := settings["url"].(string)
+	secret := settings["secret"].(string)
+	var headers map[string]string
+	if raw, present := settings["headers"]; present {
+		headers = map[string]string{}
+		for k, v := range raw.(map[string]any) {
+			headers[k] = v.(string)
+		}
+	}
+	return NewWebhookTransport(rawURL, secret, headers), nil
+}
UPSTREAM_PATCH
