package harness

import (
	"bufio"
	"encoding/base64"
	"fmt"
	"net"
	"strings"
	"testing"
	"time"
)

// Feature: SMTP listener hardening and v1.1 fixes (release notes 1.1.0).

func rawReply(br *bufio.Reader) string {
	var last string
	for {
		line, err := br.ReadString('\n')
		if err != nil {
			return last
		}
		last = strings.TrimRight(line, "\r\n")
		if len(last) < 4 || last[3] != '-' {
			return last
		}
	}
}

func listenerCfg(m *mockPostmark, addr, auth, extra string) string {
	return fmt.Sprintf(`
[smtp_listener]
listen = %q
require_tls = false
auth_required = %q
allowed_senders = ["*@example.com"]
%s

[[smtp_listener.smtp_users]]
username = "app"
password = "smtp-password-1"

[smtp_listener.transport]
type = "postmark"
[smtp_listener.transport.settings]
api_key = "test-token"
base_url = %q
`, addr, auth, extra, m.srv.URL)
}

func TestListener_SMTPOnlyConfigAccepted(t *testing.T) {
	m := newMockPostmark(t)
	if out, ok := validate(t, listenerCfg(m, "127.0.0.1:2525", "smtp-auth", "")); !ok {
		t.Errorf("a config with only [smtp_listener] must be accepted: %s", out)
	}
	p := start(t, listenerCfg(m, freeAddr(t), "smtp-auth", ""))
	_ = p
}

func TestListener_NoAuthOnPublicBindRefused(t *testing.T) {
	m := newMockPostmark(t)
	for _, listen := range []string{":2525", "0.0.0.0:2525"} {
		if out, ok := validate(t, listenerCfg(m, listen, "none", "")); ok {
			t.Errorf("auth_required = none on %q must be refused: %s", listen, out)
		}
		if out, ok := validate(t, listenerCfg(m, listen, "none", "trusted_network = true")); !ok {
			t.Errorf("trusted_network = true must allow %q: %s", listen, out)
		}
	}
	if out, ok := validate(t, listenerCfg(m, "127.0.0.1:2525", "none", "")); !ok {
		t.Errorf("a loopback bind needs no trusted_network: %s", out)
	}
}

func TestListener_AuthBruteForceGets421(t *testing.T) {
	m := newMockPostmark(t)
	addr := freeAddr(t)
	start(t, listenerCfg(m, addr, "smtp-auth", ""))
	c, err := net.Dial("tcp", addr)
	if err != nil {
		t.Fatal(err)
	}
	defer c.Close()
	br := bufio.NewReader(c)
	rawReply(br)
	fmt.Fprintf(c, "EHLO test\r\n")
	rawReply(br)
	bad := base64.StdEncoding.EncodeToString([]byte("\x00app\x00wrong"))
	var codes []string
	for i := 0; i < 14; i++ {
		_ = c.SetDeadline(time.Now().Add(5 * time.Second))
		if _, err := fmt.Fprintf(c, "AUTH PLAIN %s\r\n", bad); err != nil {
			break
		}
		r := rawReply(br)
		if len(r) < 3 {
			break
		}
		codes = append(codes, r[:3])
		if r[:3] == "421" {
			break
		}
	}
	first421 := -1
	for i, c := range codes {
		if c == "421" {
			first421 = i + 1
			break
		}
	}
	if first421 != 11 {
		t.Errorf("10 failures per minute are answered 535, the 11th gets 421 and the connection closes: codes = %v", codes)
	}
}

func TestListener_PerIPConnectionCap(t *testing.T) {
	m := newMockPostmark(t)
	addr := freeAddr(t)
	start(t, listenerCfg(m, addr, "smtp-auth", ""))
	var conns []net.Conn
	defer func() {
		for _, c := range conns {
			c.Close()
		}
	}()
	var greetings []string
	for i := 0; i < 18; i++ {
		c, err := net.Dial("tcp", addr)
		if err != nil {
			t.Fatal(err)
		}
		conns = append(conns, c)
		_ = c.SetReadDeadline(time.Now().Add(5 * time.Second))
		g := rawReply(bufio.NewReader(c))
		if len(g) >= 3 {
			greetings = append(greetings, g[:3])
		}
	}
	ok, refused := 0, 0
	for _, g := range greetings {
		switch g {
		case "220":
			ok++
		case "421":
			refused++
		}
	}
	if ok != 16 || refused != 2 {
		t.Errorf("the per-IP cap defaults to 16 concurrent connections; got %d accepted and %d refused with 421: %v", ok, refused, greetings)
	}
}

func TestListener_ConnectionCapIsConfigurable(t *testing.T) {
	m := newMockPostmark(t)
	addr := freeAddr(t)
	start(t, listenerCfg(m, addr, "smtp-auth", "max_connections_per_ip = 2"))
	var conns []net.Conn
	defer func() {
		for _, c := range conns {
			c.Close()
		}
	}()
	var greetings []string
	for i := 0; i < 4; i++ {
		c, _ := net.Dial("tcp", addr)
		conns = append(conns, c)
		_ = c.SetReadDeadline(time.Now().Add(5 * time.Second))
		g := rawReply(bufio.NewReader(c))
		if len(g) >= 3 {
			greetings = append(greetings, g[:3])
		}
	}
	if strings.Join(greetings, ",") != "220,220,421,421" {
		t.Errorf("greetings = %v", greetings)
	}
}

func TestListener_TransientProviderErrorRetriedOnce(t *testing.T) {
	m := newMockPostmark(t)
	m.failFirst(1)
	_, addr := startSMTP(t, m, nil)
	if err := sendMail(addr, crlf(hdr+"Content-Type: text/plain\n\nhello\n")); err != nil {
		t.Errorf("a transient provider error is retried once on the SMTP path, so the send succeeds: %v", err)
	}
	if m.count() != 2 {
		t.Errorf("provider saw %d requests, want 2", m.count())
	}
}

func TestEdge_MalformedBodyIsGeneric400(t *testing.T) {
	m := newMockPostmark(t)
	p := start(t, apiEndpoint(m, ""))
	req := mustPost(p.base+"/api/send", `{"message": "x"`, "application/json")
	req.Header.Set("Authorization", "Bearer k-123456789012")
	r := do(t, req)
	if r.Status != 400 {
		t.Fatalf("status %d: %s", r.Status, r.Body)
	}
	for _, leak := range []string{"unexpected", "invalid character", "EOF", "json:"} {
		if strings.Contains(string(r.Body), leak) {
			t.Errorf("raw parser errors must not be echoed to clients, body = %s", r.Body)
		}
	}
	f := formEndpoint(m, "x {{.name}}", "")
	p2 := start(t, f)
	req2 := mustPost(p2.base+"/f", "name=%zz&&=", "application/x-www-form-urlencoded")
	r2 := do(t, req2)
	if r2.Status != 400 || strings.Contains(string(r2.Body), "invalid URL escape") {
		t.Errorf("malformed form bodies get a generic 400: %d %s", r2.Status, r2.Body)
	}
}
