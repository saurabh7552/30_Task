package harness

import (
	"bufio"
	"encoding/base64"
	"fmt"
	"io"
	"mime"
	"mime/multipart"
	"net"
	"net/mail"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"
)

// Feature: v2.0 changes in the other transports (docs: features-html-body, features-attachments,
// configuration-transports-webhook sibling pages): outbound SMTP and Resend carry the HTML part and attachments;
// outbound SMTP announces hello_hostname.

// ---- minimal outbound SMTP relay -----------------------------------------------------

type relay struct {
	ln   net.Listener
	mu   sync.Mutex
	ehlo []string
	msgs []string
}

func newRelay(t *testing.T) *relay {
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	r := &relay{ln: ln}
	t.Cleanup(func() { ln.Close() })
	go func() {
		for {
			c, err := ln.Accept()
			if err != nil {
				return
			}
			go r.serve(c)
		}
	}()
	return r
}

func (r *relay) serve(c net.Conn) {
	defer c.Close()
	br := bufio.NewReader(c)
	say := func(s string) { fmt.Fprintf(c, "%s\r\n", s) }
	say("220 relay ready")
	for {
		line, err := br.ReadString('\n')
		if err != nil {
			return
		}
		line = strings.TrimRight(line, "\r\n")
		up := strings.ToUpper(line)
		switch {
		case strings.HasPrefix(up, "EHLO"), strings.HasPrefix(up, "HELO"):
			r.mu.Lock()
			r.ehlo = append(r.ehlo, strings.TrimSpace(line[4:]))
			r.mu.Unlock()
			say("250-relay")
			say("250 AUTH PLAIN")
		case strings.HasPrefix(up, "AUTH"):
			if strings.TrimSpace(up) == "AUTH PLAIN" {
				say("334 ")
				_, _ = br.ReadString('\n')
			}
			say("235 ok")
		case strings.HasPrefix(up, "MAIL FROM"), strings.HasPrefix(up, "RCPT TO"), strings.HasPrefix(up, "RSET"):
			say("250 ok")
		case strings.HasPrefix(up, "DATA"):
			say("354 go")
			var sb strings.Builder
			for {
				l, err := br.ReadString('\n')
				if err != nil {
					return
				}
				if l == ".\r\n" {
					break
				}
				sb.WriteString(strings.TrimPrefix(l, "."))
			}
			r.mu.Lock()
			r.msgs = append(r.msgs, sb.String())
			r.mu.Unlock()
			say("250 queued")
		case strings.HasPrefix(up, "QUIT"):
			say("221 bye")
			return
		default:
			say("250 ok")
		}
	}
}

func (r *relay) wait(t *testing.T) string {
	t.Helper()
	end := time.Now().Add(10 * time.Second)
	for time.Now().Before(end) {
		r.mu.Lock()
		if len(r.msgs) > 0 {
			m := r.msgs[0]
			r.mu.Unlock()
			return m
		}
		r.mu.Unlock()
		time.Sleep(100 * time.Millisecond)
	}
	t.Fatal("relay received no message")
	return ""
}

func smtpTransport(r *relay, extra string) string {
	host, port, _ := net.SplitHostPort(r.ln.Addr().String())
	return fmt.Sprintf(`
[endpoints.transport]
type = "smtp"
[endpoints.transport.settings]
host = %q
port = %s
username = "relayuser"
password = "relay-password-1"
require_tls = false
%s
`, host, port, extra)
}

func smtpEndpoint(r *relay, endpointExtra, transportExtra string) string {
	return fmt.Sprintf(`
[[endpoints]]
path = "/f"
to = ["ops@example.com"]
from = "Form <noreply@example.com>"
required = ["name"]
subject = "Form from {{.name}}"
body = %s
%s
%s`, ptoml("<p>Hello <b>{{.name}}</b></p>"), endpointExtra, smtpTransport(r, transportExtra))
}

// leaves returns every leaf part of a MIME message as (content-type, filename, decoded body).
func leaves(t *testing.T, raw string) [][3]string {
	t.Helper()
	msg, err := mail.ReadMessage(strings.NewReader(raw))
	if err != nil {
		t.Fatalf("relay message is not a valid MIME message: %v\n%s", err, raw)
	}
	var out [][3]string
	var walk func(ct, cte, disp string, body io.Reader)
	walk = func(ct, cte, disp string, body io.Reader) {
		mt, params, _ := mime.ParseMediaType(ct)
		if strings.HasPrefix(mt, "multipart/") {
			mr := multipart.NewReader(body, params["boundary"])
			for {
				p, err := mr.NextPart()
				if err != nil {
					return
				}
				walk(p.Header.Get("Content-Type"), p.Header.Get("Content-Transfer-Encoding"), p.Header.Get("Content-Disposition"), p)
			}
		}
		b, _ := io.ReadAll(body)
		switch strings.ToLower(cte) {
		case "base64":
			b, _ = base64.StdEncoding.DecodeString(strings.Join(strings.Fields(string(b)), ""))
		case "quoted-printable":
			b, _ = io.ReadAll(newQP(string(b)))
		}
		_, dp, _ := mime.ParseMediaType(disp)
		out = append(out, [3]string{mt, dp["filename"], string(b)})
	}
	walk(msg.Header.Get("Content-Type"), msg.Header.Get("Content-Transfer-Encoding"), "", msg.Body)
	return out
}

func TestTransports_SMTPSendsAlternativeAndAttachment(t *testing.T) {
	r := newRelay(t)
	cfg := smtpEndpoint(r, "body_format = \"html\"\n[endpoints.attachments]\nallowed_types = [\"application/pdf\"]\n", "")
	p := start(t, cfg)
	resp := postMultipart(t, p.base+"/f", map[string]string{"name": "Jane"}, upload{"cv", "cv.pdf", pdfBytes})
	if resp.Status != 200 {
		t.Fatalf("status %d: %s\n%s", resp.Status, resp.Body, p.logs())
	}
	var html, text, pdf bool
	for _, l := range leaves(t, r.wait(t)) {
		switch {
		case l[0] == "text/html" && strings.Contains(l[2], "<p>Hello <b>Jane</b></p>"):
			html = true
		case l[0] == "text/plain" && strings.Contains(l[2], "Hello Jane"):
			text = true
		case l[0] == "application/pdf" && l[1] == "cv.pdf" && l[2] == string(pdfBytes):
			pdf = true
		}
	}
	if !html || !text || !pdf {
		t.Errorf("html=%v text=%v pdf=%v", html, text, pdf)
	}
}

func TestTransports_SMTPHelloHostname(t *testing.T) {
	r := newRelay(t)
	p := start(t, smtpEndpoint(r, "", `hello_hostname = "mail.example.org"`))
	if resp := postForm(t, p.base+"/f", map[string]string{"name": "Jane"}); resp.Status != 200 {
		t.Fatalf("status %d: %s\n%s", resp.Status, resp.Body, p.logs())
	}
	r.wait(t)
	r.mu.Lock()
	defer r.mu.Unlock()
	if len(r.ehlo) == 0 || r.ehlo[0] != "mail.example.org" {
		t.Errorf("EHLO names = %v, want mail.example.org", r.ehlo)
	}
}

func TestTransports_SMTPHelloDefaultsToLocalhost(t *testing.T) {
	r := newRelay(t)
	p := start(t, smtpEndpoint(r, "", ""))
	if resp := postForm(t, p.base+"/f", map[string]string{"name": "Jane"}); resp.Status != 200 {
		t.Fatalf("status %d: %s\n%s", resp.Status, resp.Body, p.logs())
	}
	r.wait(t)
	r.mu.Lock()
	defer r.mu.Unlock()
	if len(r.ehlo) == 0 || r.ehlo[0] != "localhost" {
		t.Errorf("EHLO names = %v, want localhost", r.ehlo)
	}
}

// ---- Resend ---------------------------------------------------------------------------------

func TestTransports_ResendCarriesHTMLTextAndAttachments(t *testing.T) {
	var mu sync.Mutex
	var got map[string]any
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		b, _ := io.ReadAll(r.Body)
		mu.Lock()
		got = jsonMap(b)
		mu.Unlock()
		w.Header().Set("Content-Type", "application/json")
		fmt.Fprint(w, `{"id":"re-1"}`)
	}))
	t.Cleanup(srv.Close)
	cfg := fmt.Sprintf(`
[[endpoints]]
path = "/f"
to = ["ops@example.com"]
from = "Form <noreply@example.com>"
required = ["name"]
subject = "Form from {{.name}}"
body = %s
body_format = "html"
[endpoints.attachments]
allowed_types = ["application/pdf"]
[endpoints.transport]
type = "resend"
[endpoints.transport.settings]
api_key = "re_test"
base_url = %q
`, ptoml("<p>Hello <b>{{.name}}</b></p>"), srv.URL)
	p := start(t, cfg)
	if resp := postMultipart(t, p.base+"/f", map[string]string{"name": "Jane"}, upload{"cv", "cv.pdf", pdfBytes}); resp.Status != 200 {
		t.Fatalf("status %d: %s\n%s", resp.Status, resp.Body, p.logs())
	}
	mu.Lock()
	defer mu.Unlock()
	if h, _ := got["html"].(string); !strings.Contains(h, "<p>Hello <b>Jane</b></p>") {
		t.Errorf("html = %v", got["html"])
	}
	if tx, _ := got["text"].(string); !strings.Contains(tx, "Hello Jane") {
		t.Errorf("text = %v", got["text"])
	}
	as, _ := got["attachments"].([]any)
	if len(as) != 1 {
		t.Fatalf("attachments = %v", got["attachments"])
	}
	a := as[0].(map[string]any)
	if a["filename"] != "cv.pdf" || a["content"] != base64.StdEncoding.EncodeToString(pdfBytes) {
		t.Errorf("attachment = %v", a)
	}
}

var _ = strconv.Itoa
