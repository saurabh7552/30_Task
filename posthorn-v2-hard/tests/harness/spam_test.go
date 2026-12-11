package harness

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"
)

// Feature: spam checks added in 1.2 (interface sheet: reputation, proof of browser, captcha).

// mockHTTP is a tiny configurable JSON/Form endpoint that counts calls.
type mockHTTP struct {
	srv    *httptest.Server
	mu     sync.Mutex
	calls  int
	status int
	body   string
	last   string
}

func newMockHTTP(t *testing.T, status int, body string) *mockHTTP {
	m := &mockHTTP{status: status, body: body}
	m.srv = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_ = r.ParseForm()
		m.mu.Lock()
		m.calls++
		m.last = r.URL.RawQuery + "|" + r.Form.Encode()
		st, b := m.status, m.body
		m.mu.Unlock()
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(st)
		fmt.Fprint(w, b)
	}))
	t.Cleanup(m.srv.Close)
	return m
}

func (m *mockHTTP) set(status int, body string) { m.mu.Lock(); m.status, m.body = status, body; m.mu.Unlock() }
func (m *mockHTTP) count() int                  { m.mu.Lock(); defer m.mu.Unlock(); return m.calls }

func sfsHit(conf float64) string {
	return fmt.Sprintf(`{"success":1,"email":{"appears":1,"confidence":%v,"frequency":9},"ip":{"appears":0}}`, conf)
}

func formWithSpam(m *mockPostmark, spam string) string {
	return fmt.Sprintf(`
[[endpoints]]
path = "/f"
to = ["ops@example.com"]
from = "Form <noreply@example.com>"
required = ["name", "email"]
subject = "Form from {{.name}}"
body = "Name: {{.name}}"
%s
%s`, spam, pmTransport(m))
}

func repBlock(url, extra string) string {
	return fmt.Sprintf("[endpoints.reputation]\nprovider = \"stopforumspam\"\ncheck = [\"email\"]\nbase_url = %q\n%s\n", url, extra)
}

func TestSpam_ReputationBlocksKnownSpammer(t *testing.T) {
	m := newMockPostmark(t)
	sfs := newMockHTTP(t, 200, sfsHit(99.5))
	p := start(t, formWithSpam(m, "")+repBlock(sfs.srv.URL, ""))
	r := postForm(t, p.base+"/f", map[string]string{"name": "Spam", "email": "bad@example.net"})
	if r.Status != 403 {
		t.Errorf("a known spammer must be rejected with 403, got %d: %s", r.Status, r.Body)
	}
	if m.count() != 0 {
		t.Errorf("nothing must be sent")
	}
	if sfs.count() == 0 || !strings.Contains(sfs.last, "bad%40example.net") && !strings.Contains(sfs.last, "bad@example.net") {
		t.Errorf("the lookup must carry the submitter email: %q", sfs.last)
	}
}

func TestSpam_ReputationBelowThresholdAllowed(t *testing.T) {
	m := newMockPostmark(t)
	sfs := newMockHTTP(t, 200, sfsHit(50))
	p := start(t, formWithSpam(m, "")+repBlock(sfs.srv.URL, ""))
	if r := postForm(t, p.base+"/f", map[string]string{"name": "Jane", "email": "jane@example.net"}); r.Status != 200 {
		t.Errorf("confidence 50 is below the default 90, got %d: %s", r.Status, r.Body)
	}
	if m.count() != 1 {
		t.Errorf("mail must be sent")
	}
}

func TestSpam_ReputationCustomConfidence(t *testing.T) {
	m := newMockPostmark(t)
	sfs := newMockHTTP(t, 200, sfsHit(50))
	p := start(t, formWithSpam(m, "")+repBlock(sfs.srv.URL, "confidence = 40"))
	if r := postForm(t, p.base+"/f", map[string]string{"name": "Jane", "email": "jane@example.net"}); r.Status != 403 {
		t.Errorf("confidence 50 >= configured 40 must be blocked, got %d", r.Status)
	}
}

func TestSpam_ReputationFailsOpenByDefault(t *testing.T) {
	m := newMockPostmark(t)
	sfs := newMockHTTP(t, 500, `{}`)
	p := start(t, formWithSpam(m, "")+repBlock(sfs.srv.URL, ""))
	if r := postForm(t, p.base+"/f", map[string]string{"name": "Jane", "email": "jane@example.net"}); r.Status != 200 || m.count() != 1 {
		t.Errorf("a provider outage must not block real mail: %d (sent %d)", r.Status, m.count())
	}
	p2 := start(t, formWithSpam(m, "")+repBlock(sfs.srv.URL, "fail_open = false"))
	before := m.count()
	if r := postForm(t, p2.base+"/f", map[string]string{"name": "Jane", "email": "jane@example.net"}); r.Status == 200 && m.count() > before {
		t.Errorf("fail_open = false must block on a provider outage, got %d", r.Status)
	}
}

func TestSpam_ReputationResultsAreCached(t *testing.T) {
	m := newMockPostmark(t)
	sfs := newMockHTTP(t, 200, sfsHit(10))
	p := start(t, formWithSpam(m, "")+repBlock(sfs.srv.URL, ""))
	for i := 0; i < 3; i++ {
		if r := postForm(t, p.base+"/f", map[string]string{"name": "Jane", "email": "same@example.net"}); r.Status != 200 {
			t.Fatalf("status %d", r.Status)
		}
	}
	if n := sfs.count(); n != 1 {
		t.Errorf("lookups for the same identity are cached, provider saw %d", n)
	}
}

func TestSpam_ProofOfBrowserFlow(t *testing.T) {
	m := newMockPostmark(t)
	p := start(t, formWithSpam(m, "[endpoints.proof_of_browser]\nsecret = \"0123456789abcdef0123\"\nttl = \"30m\"\n"))
	g := do(t, mustGet(p.base+"/f"))
	tok, _ := g.json(t)["token"].(string)
	if g.Status != 200 || tok == "" {
		t.Fatalf("GET must return a token: %d %s", g.Status, g.Body)
	}
	if r := postForm(t, p.base+"/f", map[string]string{"name": "Bot", "email": "b@example.net"}); r.Status != 403 {
		t.Errorf("a missing token must be 403, got %d", r.Status)
	}
	if r := postForm(t, p.base+"/f", map[string]string{"name": "Bot", "email": "b@example.net", "_pob_token": tok + "x"}); r.Status != 403 {
		t.Errorf("a forged token must be 403, got %d", r.Status)
	}
	if r := postForm(t, p.base+"/f", map[string]string{"name": "Jane", "email": "j@example.net", "_pob_token": tok}); r.Status != 200 {
		t.Errorf("a valid token must pass, got %d: %s", r.Status, r.Body)
	}
	if m.count() != 1 {
		t.Errorf("only the valid submission is sent, got %d", m.count())
	}
}

func TestSpam_ProofOfBrowserMinAge(t *testing.T) {
	m := newMockPostmark(t)
	p := start(t, formWithSpam(m, "[endpoints.proof_of_browser]\nsecret = \"0123456789abcdef0123\"\nttl = \"30m\"\nmin_age = \"2s\"\n"))
	tok, _ := do(t, mustGet(p.base+"/f")).json(t)["token"].(string)
	if r := postForm(t, p.base+"/f", map[string]string{"name": "Fast", "email": "f@example.net", "_pob_token": tok}); r.Status != 403 {
		t.Errorf("a token used before min_age must be 403, got %d", r.Status)
	}
	time.Sleep(2500 * time.Millisecond)
	if r := postForm(t, p.base+"/f", map[string]string{"name": "Slow", "email": "s@example.net", "_pob_token": tok}); r.Status != 200 {
		t.Errorf("the same token after min_age must pass, got %d: %s", r.Status, r.Body)
	}
}

func TestSpam_CaptchaTurnstile(t *testing.T) {
	m := newMockPostmark(t)
	ts := newMockHTTP(t, 200, `{"success":true}`)
	cfg := formWithSpam(m, "") + fmt.Sprintf("[endpoints.captcha]\nprovider = \"turnstile\"\nsecret_key = \"sec-key\"\nbase_url = %q\n", ts.srv.URL)
	p := start(t, cfg)
	if r := postForm(t, p.base+"/f", map[string]string{"name": "Jane", "email": "j@example.net", "cf-turnstile-response": "tok1"}); r.Status != 200 {
		t.Fatalf("valid token: %d %s", r.Status, r.Body)
	}
	if m.count() != 1 {
		t.Fatalf("a verified submission must be sent")
	}
	if !strings.Contains(ts.last, "sec-key") || !strings.Contains(ts.last, "tok1") {
		t.Errorf("verification request must carry the secret and the token: %q", ts.last)
	}
	ts.set(200, `{"success":false}`)
	good := postForm(t, p.base+"/f", map[string]string{"name": "Jane", "email": "j@example.net", "cf-turnstile-response": "tok1"})
	bad := postForm(t, p.base+"/f", map[string]string{"name": "Bot", "email": "b@example.net", "cf-turnstile-response": "tok2"})
	missing := postForm(t, p.base+"/f", map[string]string{"name": "Bot", "email": "b@example.net"})
	if bad.Status != 200 || missing.Status != 200 {
		t.Errorf("a rejected or missing token answers a silent 200, got %d and %d", bad.Status, missing.Status)
	}
	if m.count() != 1 {
		t.Errorf("rejected submissions must not be sent, provider saw %d", m.count())
	}
	_ = good
	strip := func(r resp) string {
		j := r.json(t)
		delete(j, "submission_id") // a fresh id per request, as for the honeypot
		b, _ := json.Marshal(j)
		return string(b)
	}
	if strip(bad) != strip(missing) {
		t.Errorf("responses to a failed and a missing token must be identical:\n%s\n%s", bad.Body, missing.Body)
	}
}

func TestSpam_CaptchaProviderOutageFailsClosedByDefault(t *testing.T) {
	m := newMockPostmark(t)
	ts := newMockHTTP(t, 500, `oops`)
	cfg := formWithSpam(m, "") + fmt.Sprintf("[endpoints.captcha]\nprovider = \"turnstile\"\nsecret_key = \"sec-key\"\nbase_url = %q\n", ts.srv.URL)
	p := start(t, cfg)
	postForm(t, p.base+"/f", map[string]string{"name": "Jane", "email": "j@example.net", "cf-turnstile-response": "tok"})
	if m.count() != 0 {
		t.Errorf("on_provider_error defaults to closed: nothing may be sent during an outage")
	}
	open := formWithSpam(m, "") + fmt.Sprintf("[endpoints.captcha]\nprovider = \"turnstile\"\nsecret_key = \"sec-key\"\non_provider_error = \"open\"\nbase_url = %q\n", ts.srv.URL)
	p2 := start(t, open)
	if r := postForm(t, p2.base+"/f", map[string]string{"name": "Jane", "email": "j@example.net", "cf-turnstile-response": "tok"}); r.Status != 200 || m.count() != 1 {
		t.Errorf("on_provider_error = open must let the submission through: %d (sent %d)", r.Status, m.count())
	}
}

func TestSpam_APIModeRejectsSpamBlocks(t *testing.T) {
	m := newMockPostmark(t)
	for name, block := range map[string]string{
		"reputation": "[endpoints.reputation]\nprovider = \"stopforumspam\"\ncheck = [\"email\"]\n",
		"captcha":    "[endpoints.captcha]\nprovider = \"turnstile\"\nsecret_key = \"s\"\n",
		"pob":        "[endpoints.proof_of_browser]\nttl = \"30m\"\n",
	} {
		if out, ok := validate(t, apiEndpoint(m, "")+block); ok {
			t.Errorf("%s: API-mode endpoints reject form-only spam blocks at parse time: %s", name, out)
		}
	}
}

func TestSpam_ConfigValidation(t *testing.T) {
	m := newMockPostmark(t)
	bad := map[string]string{
		"rep_no_check":     "[endpoints.reputation]\nprovider = \"stopforumspam\"\n",
		"rep_bad_provider": "[endpoints.reputation]\nprovider = \"nope\"\ncheck = [\"email\"]\n",
		"captcha_no_key":   "[endpoints.captcha]\nprovider = \"turnstile\"\n",
		"pob_age_gt_ttl":   "[endpoints.proof_of_browser]\nttl = \"1m\"\nmin_age = \"5m\"\n",
	}
	for name, block := range bad {
		if out, ok := validate(t, formWithSpam(m, "")+block); ok {
			t.Errorf("%s: invalid spam config accepted: %s", name, out)
		}
	}
}
