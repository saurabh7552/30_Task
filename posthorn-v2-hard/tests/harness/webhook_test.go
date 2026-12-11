package harness

import (
	"encoding/json"
	"fmt"
	"strings"
	"testing"
)

// Feature: webhook transport (docs: configuration-transports-webhook).

const hookSecret = "0123456789abcdef-secret"

func webhookTransport(url, extraSettings string) string {
	return fmt.Sprintf(`
[endpoints.transport]
type = "webhook"
[endpoints.transport.settings]
url = %q
secret = %q
%s
`, url, hookSecret, extraSettings)
}

func webhookAPIEndpoint(url, extraSettings, extra string) string {
	return fmt.Sprintf(`
[[endpoints]]
path = "/api/send"
to = ["ops@example.com"]
from = "Posthorn <noreply@example.com>"
auth = "api-key"
api_keys = ["k-123456789012"]
required = ["message"]
subject = "Subject {{.message}}"
body = "{{.message}}"
%s
%s`, extra, webhookTransport(url, extraSettings))
}

func TestWebhook_DeliversSignedStructuredPayload(t *testing.T) {
	rc := newMockReceiver(t)
	p := start(t, webhookAPIEndpoint(rc.srv.URL, "", ""))
	r := postJSON(t, p.base+"/api/send", "k-123456789012", map[string]any{"message": "hello"})
	if r.Status != 200 {
		t.Fatalf("status %d: %s", r.Status, r.Body)
	}
	id, _ := r.json(t)["submission_id"].(string)
	h := rc.waitOne(t, 5e9)
	if got, want := h.Header.Get("X-Posthorn-Signature"), signed(hookSecret, h.Body); got != want {
		t.Errorf("signature = %q, want %q", got, want)
	}
	if ct := h.Header.Get("Content-Type"); !strings.HasPrefix(ct, "application/json") {
		t.Errorf("Content-Type = %q", ct)
	}
	var pl map[string]any
	if err := json.Unmarshal(h.Body, &pl); err != nil {
		t.Fatalf("payload is not JSON: %s", h.Body)
	}
	if pl["submission_id"] != id || pl["subject"] != "Subject hello" || pl["body_text"] != "hello" ||
		pl["from"] != "Posthorn <noreply@example.com>" {
		t.Errorf("payload = %s", h.Body)
	}
	to, _ := pl["to"].([]any)
	if len(to) != 1 || to[0] != "ops@example.com" {
		t.Errorf("to = %v", pl["to"])
	}
	fields, _ := pl["fields"].(map[string]any)
	msg, _ := fields["message"].([]any)
	if len(msg) != 1 || msg[0] != "hello" {
		t.Errorf("fields = %v", pl["fields"])
	}
}

func TestWebhook_HTMLBodyIncluded(t *testing.T) {
	rc := newMockReceiver(t)
	p := start(t, webhookAPIEndpoint(rc.srv.URL, "", `body_format = "html"`))
	// body is "{{.message}}" rendered as escaped html
	if r := postJSON(t, p.base+"/api/send", "k-123456789012", map[string]any{"message": "a<b"}); r.Status != 200 {
		t.Fatalf("status %d: %s", r.Status, r.Body)
	}
	var pl map[string]any
	_ = json.Unmarshal(rc.waitOne(t, 5e9).Body, &pl)
	if h, _ := pl["body_html"].(string); !strings.Contains(h, "a&lt;b") {
		t.Errorf("body_html = %v", pl["body_html"])
	}
}

func TestWebhook_FormFieldsArePassedRaw(t *testing.T) {
	rc := newMockReceiver(t)
	cfg := fmt.Sprintf(`
[[endpoints]]
path = "/f"
to = ["ops@example.com"]
from = "Form <noreply@example.com>"
required = ["name"]
subject = "Form from {{.name}}"
body = "{{.name}}"
%s`, webhookTransport(rc.srv.URL, ""))
	p := start(t, cfg)
	if r := postForm(t, p.base+"/f", map[string]string{"name": "Jane", "note": "raw <b> value"}); r.Status != 200 {
		t.Fatalf("status %d: %s", r.Status, r.Body)
	}
	var pl map[string]any
	_ = json.Unmarshal(rc.waitOne(t, 5e9).Body, &pl)
	f, _ := pl["fields"].(map[string]any)
	note, _ := f["note"].([]any)
	if len(note) != 1 || note[0] != "raw <b> value" {
		t.Errorf("fields = %v", pl["fields"])
	}
}

func TestWebhook_TerminalAndTransientErrors(t *testing.T) {
	rc := newMockReceiver(t)
	p := start(t, webhookAPIEndpoint(rc.srv.URL, "", ""))
	rc.setStatus(400)
	if r := postJSON(t, p.base+"/api/send", "k-123456789012", map[string]any{"message": "x"}); r.Status != 502 {
		t.Errorf("receiver 4xx must be terminal (502), got %d", r.Status)
	}
	if n := rc.count(); n != 1 {
		t.Errorf("terminal error must not be retried, receiver saw %d requests", n)
	}
	rc.setStatus(503)
	before := rc.count()
	if r := postJSON(t, p.base+"/api/send", "k-123456789012", map[string]any{"message": "y"}); r.Status != 502 {
		t.Errorf("exhausted transient errors without storage give 502, got %d", r.Status)
	}
	if n := rc.count() - before; n != 2 {
		t.Errorf("transient error is retried once, receiver saw %d requests", n)
	}
}

func TestWebhook_ConfigValidation(t *testing.T) {
	rc := newMockReceiver(t)
	cases := map[string]string{
		"secret_too_short":   strings.Replace(webhookAPIEndpoint(rc.srv.URL, "", ""), hookSecret, "short", 1),
		"relative_url":       webhookAPIEndpoint("/relative", "", ""),
		"ftp_url":            webhookAPIEndpoint("ftp://example.com/x", "", ""),
	}
	for name, cfg := range cases {
		if out, ok := validate(t, cfg); ok {
			t.Errorf("%s: validate accepted an invalid webhook config: %s", name, out)
		}
	}
	if out, ok := validate(t, webhookAPIEndpoint(rc.srv.URL, "", "")); !ok {
		t.Errorf("valid webhook config rejected: %s", out)
	}
}
