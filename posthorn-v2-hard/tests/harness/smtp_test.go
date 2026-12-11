package harness

import (
	"encoding/base64"
	"fmt"
	"net/smtp"
	"strings"
	"testing"
)

// Feature: SMTP listener changes in v2.0 (docs: features-html-body "SMTP listener", features-storage).

func smtpConfig(m *mockPostmark, addr, extra string) string {
	return fmt.Sprintf(`
[smtp_listener]
listen = %q
require_tls = false
auth_required = "smtp-auth"
allowed_senders = ["*@example.com"]

[[smtp_listener.smtp_users]]
username = "app"
password = "smtp-password-1"

[smtp_listener.transport]
type = "postmark"
[smtp_listener.transport.settings]
api_key = "test-token"
base_url = %q
%s
`, addr, m.srv.URL, extra)
}

func startSMTP(t *testing.T, m *mockPostmark, extra func(string) string) (*proc, string) {
	t.Helper()
	addr := freeAddr(t)
	dir := t.TempDir()
	cfg := smtpConfig(m, addr, "") + apiEndpoint(m, "")
	if extra != nil {
		cfg += extra(dir)
	}
	return startIn(t, dir, cfg), addr
}

func sendMail(addr, body string) error {
	auth := smtp.PlainAuth("", "app", "smtp-password-1", "127.0.0.1")
	return smtp.SendMail(addr, auth, "sender@example.com", []string{"ops@example.com"}, []byte(body))
}

func crlf(s string) string { return strings.ReplaceAll(s, "\n", "\r\n") }

const hdr = "From: sender@example.com\nTo: ops@example.com\nSubject: Greetings\nMIME-Version: 1.0\n"

func TestSMTP_HTMLOnlyMessageAccepted(t *testing.T) {
	m := newMockPostmark(t)
	_, addr := startSMTP(t, m, nil)
	err := sendMail(addr, crlf(hdr+"Content-Type: text/html; charset=utf-8\n\n<p>Hello <b>team</b></p>\n"))
	if err != nil {
		t.Fatalf("HTML-only mail must be accepted: %v", err)
	}
	got := m.last(t)
	if !strings.Contains(m.s(got, "HtmlBody"), "<p>Hello <b>team</b></p>") {
		t.Errorf("HtmlBody = %q", m.s(got, "HtmlBody"))
	}
	if txt := m.s(got, "TextBody"); !strings.Contains(txt, "Hello team") || strings.Contains(txt, "<") {
		t.Errorf("TextBody must be derived from the HTML, got %q", txt)
	}
}

func TestSMTP_MultipartAlternativeMapsBothParts(t *testing.T) {
	m := newMockPostmark(t)
	_, addr := startSMTP(t, m, nil)
	body := hdr + "Content-Type: multipart/alternative; boundary=BOUND\n\n" +
		"--BOUND\nContent-Type: text/plain; charset=utf-8\n\nplain version\n" +
		"--BOUND\nContent-Type: text/html; charset=utf-8\n\n<p>html version</p>\n--BOUND--\n"
	if err := sendMail(addr, crlf(body)); err != nil {
		t.Fatal(err)
	}
	got := m.last(t)
	if !strings.Contains(m.s(got, "TextBody"), "plain version") || !strings.Contains(m.s(got, "HtmlBody"), "<p>html version</p>") {
		t.Errorf("text=%q html=%q", m.s(got, "TextBody"), m.s(got, "HtmlBody"))
	}
}

func TestSMTP_QuotedPrintableIsDecoded(t *testing.T) {
	m := newMockPostmark(t)
	_, addr := startSMTP(t, m, nil)
	body := hdr + "Content-Type: text/plain; charset=utf-8\nContent-Transfer-Encoding: quoted-printable\n\nprice =3D 5 =E2=82=AC and a long line that is soft=\n wrapped here\n"
	if err := sendMail(addr, crlf(body)); err != nil {
		t.Fatal(err)
	}
	txt := m.s(m.last(t), "TextBody")
	if !strings.Contains(txt, "price = 5 €") || !strings.Contains(txt, "soft wrapped here") || strings.Contains(txt, "=3D") {
		t.Errorf("TextBody = %q", txt)
	}
}

func TestSMTP_Base64IsDecoded(t *testing.T) {
	m := newMockPostmark(t)
	_, addr := startSMTP(t, m, nil)
	enc := base64.StdEncoding.EncodeToString([]byte("decoded base64 body"))
	body := hdr + "Content-Type: text/plain; charset=utf-8\nContent-Transfer-Encoding: base64\n\n" + enc + "\n"
	if err := sendMail(addr, crlf(body)); err != nil {
		t.Fatal(err)
	}
	if txt := m.s(m.last(t), "TextBody"); !strings.Contains(txt, "decoded base64 body") {
		t.Errorf("TextBody = %q", txt)
	}
}

func TestSMTP_HTMLQuotedPrintableDecoded(t *testing.T) {
	m := newMockPostmark(t)
	_, addr := startSMTP(t, m, nil)
	body := hdr + "Content-Type: text/html; charset=utf-8\nContent-Transfer-Encoding: quoted-printable\n\n<a href=3D\"https://x.example/y\">go</a>\n"
	if err := sendMail(addr, crlf(body)); err != nil {
		t.Fatal(err)
	}
	got := m.last(t)
	if h := m.s(got, "HtmlBody"); !strings.Contains(h, `<a href="https://x.example/y">go</a>`) {
		t.Errorf("HtmlBody = %q", h)
	}
	if txt := m.s(got, "TextBody"); !strings.Contains(txt, "go (https://x.example/y)") {
		t.Errorf("TextBody = %q", txt)
	}
}

func TestSMTP_QueuedMessageAnswers250(t *testing.T) {
	m := newMockPostmark(t)
	m.setStatus(500)
	_, addr := startSMTP(t, m, func(dir string) string { return storageBlock(dir) })
	if err := sendMail(addr, crlf(hdr+"Content-Type: text/plain\n\nhello\n")); err != nil {
		t.Errorf("with storage, a transient provider failure is queued and the listener answers 250: %v", err)
	}
}
