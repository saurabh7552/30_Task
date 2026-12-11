package harness

// Black-box helpers: build nothing here (the verifier builds the binary and passes
// POSTHORN_BIN); everything below drives the binary through its documented surface:
// TOML config, HTTP, the CLI, and mock provider / receiver servers.

import (
	"bytes"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"mime/quotedprintable"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"syscall"
	"testing"
	"time"
)

func binPath(t *testing.T) string {
	t.Helper()
	p := os.Getenv("POSTHORN_BIN")
	if p == "" {
		t.Fatal("POSTHORN_BIN not set")
	}
	return p
}

// ---- mock Postmark -----------------------------------------------------------

type pmReq struct {
	Header http.Header
	Raw    []byte
	JSON   map[string]any
}

type mockPostmark struct {
	srv *httptest.Server
	mu  sync.Mutex
	// status is returned for every /email call; 0 means 200.
	status int
	failN  int // the first failN requests answer 500, then status applies
	reqs   []pmReq
	seq    int
}

func newMockPostmark(t *testing.T) *mockPostmark {
	m := &mockPostmark{}
	m.srv = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		b, _ := io.ReadAll(r.Body)
		var j map[string]any
		_ = json.Unmarshal(b, &j)
		m.mu.Lock()
		m.reqs = append(m.reqs, pmReq{Header: r.Header.Clone(), Raw: b, JSON: j})
		st := m.status
		if m.failN > 0 {
			m.failN--
			st = 500
		}
		m.seq++
		id := fmt.Sprintf("pm-msg-%d", m.seq)
		m.mu.Unlock()
		w.Header().Set("Content-Type", "application/json")
		if st == 0 {
			st = 200
		}
		w.WriteHeader(st)
		if st == 200 {
			fmt.Fprintf(w, `{"ErrorCode":0,"Message":"OK","MessageID":%q,"SubmittedAt":"2026-08-02T10:00:00Z"}`, id)
		} else {
			fmt.Fprintf(w, `{"ErrorCode":%d,"Message":"mock failure"}`, st)
		}
	}))
	t.Cleanup(m.srv.Close)
	return m
}

func (m *mockPostmark) setStatus(s int) { m.mu.Lock(); m.status = s; m.mu.Unlock() }
func (m *mockPostmark) failFirst(n int) { m.mu.Lock(); m.failN = n; m.mu.Unlock() }
func (m *mockPostmark) count() int      { m.mu.Lock(); defer m.mu.Unlock(); return len(m.reqs) }
func (m *mockPostmark) last(t *testing.T) pmReq {
	t.Helper()
	m.mu.Lock()
	defer m.mu.Unlock()
	if len(m.reqs) == 0 {
		t.Fatal("provider received no request")
	}
	return m.reqs[len(m.reqs)-1]
}
func (m *mockPostmark) waitCount(t *testing.T, n int, d time.Duration) {
	t.Helper()
	end := time.Now().Add(d)
	for time.Now().Before(end) {
		if m.count() >= n {
			return
		}
		time.Sleep(100 * time.Millisecond)
	}
	t.Fatalf("provider got %d requests, wanted %d", m.count(), n)
}
func (m *mockPostmark) s(r pmReq, k string) string {
	v, _ := r.JSON[k].(string)
	return v
}

// ---- mock receiver (webhook transport / lifecycle forwarding) ---------------------

type hookReq struct {
	Header http.Header
	Body   []byte
}

type mockReceiver struct {
	srv    *httptest.Server
	mu     sync.Mutex
	reqs   []hookReq
	status int
}

func newMockReceiver(t *testing.T) *mockReceiver {
	m := &mockReceiver{}
	m.srv = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		b, _ := io.ReadAll(r.Body)
		m.mu.Lock()
		m.reqs = append(m.reqs, hookReq{Header: r.Header.Clone(), Body: b})
		st := m.status
		m.mu.Unlock()
		if st == 0 {
			st = 200
		}
		w.WriteHeader(st)
	}))
	t.Cleanup(m.srv.Close)
	return m
}

func (m *mockReceiver) setStatus(s int) { m.mu.Lock(); m.status = s; m.mu.Unlock() }
func (m *mockReceiver) count() int      { m.mu.Lock(); defer m.mu.Unlock(); return len(m.reqs) }
func (m *mockReceiver) waitOne(t *testing.T, d time.Duration) hookReq {
	t.Helper()
	end := time.Now().Add(d)
	for time.Now().Before(end) {
		m.mu.Lock()
		if len(m.reqs) > 0 {
			r := m.reqs[0]
			m.mu.Unlock()
			return r
		}
		m.mu.Unlock()
		time.Sleep(100 * time.Millisecond)
	}
	t.Fatal("receiver got no request")
	return hookReq{}
}

func signed(secret string, body []byte) string {
	mac := hmac.New(sha256.New, []byte(secret))
	mac.Write(body)
	return "sha256=" + hex.EncodeToString(mac.Sum(nil))
}

// ---- posthorn process ------------------------------------------------------------

type proc struct {
	t      *testing.T
	cmd    *exec.Cmd
	base   string
	cfg    string
	dir    string
	out    *bytes.Buffer
	exited chan struct{}
}

func freeAddr(t *testing.T) string {
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	a := l.Addr().String()
	l.Close()
	return a
}

// writeConfig writes cfg into dir and returns its path.
func writeConfig(t *testing.T, dir, cfg string) string {
	p := filepath.Join(dir, "posthorn.toml")
	if err := os.WriteFile(p, []byte(cfg), 0o600); err != nil {
		t.Fatal(err)
	}
	return p
}

// startIn starts posthorn on a fresh port with the config text, in dir.
func startIn(t *testing.T, dir, cfg string) *proc {
	t.Helper()
	cfgPath := writeConfig(t, dir, cfg)
	addr := freeAddr(t)
	p := &proc{t: t, base: "http://" + addr, cfg: cfgPath, dir: dir, out: &bytes.Buffer{}, exited: make(chan struct{})}
	p.cmd = exec.Command(binPath(t), "serve", "--config", cfgPath, "--listen", addr)
	p.cmd.Dir = dir
	p.cmd.Stdout = p.out
	p.cmd.Stderr = p.out
	if err := p.cmd.Start(); err != nil {
		t.Fatal(err)
	}
	go func() { _ = p.cmd.Wait(); close(p.exited) }()
	t.Cleanup(p.stop)
	end := time.Now().Add(15 * time.Second)
	for time.Now().Before(end) {
		select {
		case <-p.exited:
			t.Fatalf("posthorn exited early:\n%s", p.out.String())
		default:
		}
		if r, err := http.Get(p.base + "/healthz"); err == nil {
			r.Body.Close()
			return p
		}
		time.Sleep(100 * time.Millisecond)
	}
	t.Fatalf("posthorn did not come up:\n%s", p.out.String())
	return nil
}

func start(t *testing.T, cfg string) *proc { return startIn(t, t.TempDir(), cfg) }

func (p *proc) stop() {
	select {
	case <-p.exited:
		return
	default:
	}
	_ = p.cmd.Process.Signal(syscall.SIGTERM)
	select {
	case <-p.exited:
	case <-time.After(20 * time.Second):
		_ = p.cmd.Process.Kill()
		<-p.exited
	}
}

func (p *proc) logs() string { return p.out.String() }

// run executes a CLI subcommand with the binary and returns stdout+stderr and the exit code.
func run(t *testing.T, dir string, args ...string) (string, int) {
	t.Helper()
	cmd := exec.Command(binPath(t), args...)
	cmd.Dir = dir
	var b bytes.Buffer
	cmd.Stdout, cmd.Stderr = &b, &b
	err := cmd.Run()
	code := 0
	if err != nil {
		if ee, ok := err.(*exec.ExitError); ok {
			code = ee.ExitCode()
		} else {
			t.Fatal(err)
		}
	}
	return b.String(), code
}

// validate runs `posthorn validate` on cfg and returns (output, ok).
func validate(t *testing.T, cfg string) (string, bool) {
	t.Helper()
	dir := t.TempDir()
	p := writeConfig(t, dir, cfg)
	out, code := run(t, dir, "validate", "--config", p)
	return out, code == 0
}

// ---- HTTP helpers ------------------------------------------------------------------

type resp struct {
	Status int
	Body   []byte
	Header http.Header
}

func (r resp) json(t *testing.T) map[string]any {
	t.Helper()
	var m map[string]any
	if err := json.Unmarshal(r.Body, &m); err != nil {
		t.Fatalf("response is not JSON (%d): %s", r.Status, r.Body)
	}
	return m
}

func do(t *testing.T, req *http.Request) resp {
	t.Helper()
	c := &http.Client{Timeout: 30 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	r, err := c.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer r.Body.Close()
	b, _ := io.ReadAll(r.Body)
	return resp{r.StatusCode, b, r.Header}
}

func postJSON(t *testing.T, url, key string, body any, hdr ...string) resp {
	t.Helper()
	b, _ := json.Marshal(body)
	req, _ := http.NewRequest("POST", url, bytes.NewReader(b))
	req.Header.Set("Content-Type", "application/json")
	if key != "" {
		req.Header.Set("Authorization", "Bearer "+key)
	}
	for i := 0; i+1 < len(hdr); i += 2 {
		req.Header.Set(hdr[i], hdr[i+1])
	}
	return do(t, req)
}

func postForm(t *testing.T, url string, vals map[string]string) resp {
	t.Helper()
	var sb strings.Builder
	first := true
	for k, v := range vals {
		if !first {
			sb.WriteByte('&')
		}
		first = false
		sb.WriteString(urlEscape(k) + "=" + urlEscape(v))
	}
	req, _ := http.NewRequest("POST", url, strings.NewReader(sb.String()))
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	req.Header.Set("Accept", "application/json")
	return do(t, req)
}

func urlEscape(s string) string {
	var sb strings.Builder
	for _, c := range []byte(s) {
		if c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == '-' || c == '_' || c == '.' {
			sb.WriteByte(c)
		} else {
			fmt.Fprintf(&sb, "%%%02X", c)
		}
	}
	return sb.String()
}

func ptoml(s string) string { return fmt.Sprintf("%q", s) }

// endpoint config fragments ---------------------------------------------------------

func pmTransport(m *mockPostmark) string {
	return fmt.Sprintf(`
[endpoints.transport]
type = "postmark"
[endpoints.transport.settings]
api_key = "test-token"
base_url = %q
`, m.srv.URL)
}

// apiEndpoint is an API-mode endpoint on /api/send delivering through the mock Postmark.
func apiEndpoint(m *mockPostmark, extra string) string {
	return fmt.Sprintf(`
[[endpoints]]
path = "/api/send"
to = ["ops@example.com"]
from = "Posthorn <noreply@example.com>"
auth = "api-key"
api_keys = ["k-123456789012"]
required = ["message"]
subject = "Hello"
body = "{{.message}}"
%s
%s`, extra, pmTransport(m))
}

// formEndpoint is a form-mode endpoint on /f delivering through the mock Postmark.
func formEndpoint(m *mockPostmark, body, extra string) string {
	return fmt.Sprintf(`
[[endpoints]]
path = "/f"
to = ["ops@example.com"]
from = "Form <noreply@example.com>"
required = ["name"]
subject = "Form from {{.name}}"
body = %s
%s
%s`, ptoml(body), extra, pmTransport(m))
}

func storageBlock(dir string) string {
	return fmt.Sprintf("\n[storage]\npath = %q\n", filepath.Join(dir, "posthorn.db"))
}

func jsonMap(b []byte) map[string]any {
	var m map[string]any
	_ = json.Unmarshal(b, &m)
	return m
}

func newQP(s string) io.Reader { return quotedprintable.NewReader(strings.NewReader(s)) }

func mustPost(url, body, ct string) *http.Request {
	r, _ := http.NewRequest("POST", url, strings.NewReader(body))
	r.Header.Set("Content-Type", ct)
	return r
}

func (m *mockReceiver) last() hookReq {
	m.mu.Lock()
	defer m.mu.Unlock()
	if len(m.reqs) == 0 {
		return hookReq{}
	}
	return m.reqs[len(m.reqs)-1]
}

func (m *mockReceiver) waitCount(t *testing.T, n int, d time.Duration) {
	t.Helper()
	end := time.Now().Add(d)
	for time.Now().Before(end) {
		if m.count() >= n {
			return
		}
		time.Sleep(100 * time.Millisecond)
	}
	t.Fatalf("receiver got %d requests, wanted %d", m.count(), n)
}
