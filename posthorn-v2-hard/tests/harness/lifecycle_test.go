package harness

import (
	"encoding/json"
	"fmt"
	"net/http"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// Feature: lifecycle events and suppression (docs: features-lifecycle).

const (
	evUser = "postmark"
	evPass = "events-password-1"
)

func lifecycleBlock() string {
	return fmt.Sprintf("\n[lifecycle]\nbasic_auth_username = %q\nbasic_auth_password = %q\n", evUser, evPass)
}

// lifecycleConfig: API endpoint (optionally with a forwarding webhook) + storage + lifecycle.
func lifecycleConfig(m *mockPostmark, dir string, to string, hook *mockReceiver) string {
	extra := ""
	if hook != nil {
		extra = fmt.Sprintf("webhook_url = %q\nwebhook_secret = %q\n", hook.srv.URL, hookSecret)
	}
	cfg := strings.Replace(apiEndpoint(m, extra), `to = ["ops@example.com"]`, "to = "+to, 1)
	return cfg + storageBlock(dir) + lifecycleBlock()
}

func postEvent(t *testing.T, p *proc, payload map[string]any, user, pass string) resp {
	t.Helper()
	b, _ := json.Marshal(payload)
	req, _ := http.NewRequest("POST", p.base+"/events/postmark", strings.NewReader(string(b)))
	req.Header.Set("Content-Type", "application/json")
	if user != "" || pass != "" {
		req.SetBasicAuth(user, pass)
	}
	return do(t, req)
}

func bounceEvent(typ, recordType, messageID, email string) map[string]any {
	return map[string]any{
		"RecordType": recordType, "ID": 42, "Type": typ, "MessageID": messageID, "Email": email,
		"From": "noreply@example.com", "BouncedAt": "2026-08-02T10:00:00Z", "MessageStream": "outbound",
		"Details": "test event", "Inactive": true, "Subject": "Hello",
	}
}

func hardBounce(id, email string) map[string]any { return bounceEvent("HardBounce", "Bounce", id, email) }

// sendAndGetID sends one message and returns the submission_id and the provider message id.
func sendAndGetID(t *testing.T, p *proc, m *mockPostmark, msg string) (string, string) {
	t.Helper()
	r := sendAPI(t, p, msg)
	if r.Status != 200 {
		t.Fatalf("send: %d %s", r.Status, r.Body)
	}
	id, _ := r.json(t)["submission_id"].(string)
	m.mu.Lock()
	pm := fmt.Sprintf("pm-msg-%d", m.seq)
	m.mu.Unlock()
	return id, pm
}

func TestLifecycle_ConfigRequirements(t *testing.T) {
	m := newMockPostmark(t)
	if out, ok := validate(t, apiEndpoint(m, "")+lifecycleBlock()); ok {
		t.Errorf("[lifecycle] without [storage] must be rejected: %s", out)
	}
	dir := t.TempDir()
	noPass := apiEndpoint(m, "") + storageBlock(dir) + "\n[lifecycle]\nbasic_auth_username = \"postmark\"\n"
	if out, ok := validate(t, noPass); ok {
		t.Errorf("[lifecycle] without a password must be rejected (never open): %s", out)
	}
	short := apiEndpoint(m, `webhook_url = "https://app.example/events"
webhook_secret = "tooshort"`) + storageBlock(dir) + lifecycleBlock()
	if out, ok := validate(t, short); ok {
		t.Errorf("webhook_secret under 16 bytes must be rejected: %s", out)
	}
	if out, ok := validate(t, lifecycleConfig(m, dir, `["ops@example.com"]`, nil)); !ok {
		t.Errorf("valid lifecycle config rejected: %s", out)
	}
}

func TestLifecycle_EventEndpointRequiresBasicAuth(t *testing.T) {
	m := newMockPostmark(t)
	dir := t.TempDir()
	p := startIn(t, dir, lifecycleConfig(m, dir, `["ops@example.com"]`, nil))
	_, pm := sendAndGetID(t, p, m, "hello")
	ev := hardBounce(pm, "ops@example.com")
	if r := postEvent(t, p, ev, "", ""); r.Status != 401 {
		t.Errorf("no credentials: %d", r.Status)
	}
	if r := postEvent(t, p, ev, evUser, "wrong-password"); r.Status != 401 {
		t.Errorf("wrong password: %d", r.Status)
	}
	if r := sendAPI(t, p, "again"); r.Status != 200 || r.json(t)["status"] == "suppressed" {
		t.Errorf("an unauthenticated event must not suppress anything: %d %s", r.Status, r.Body)
	}
	if r := postEvent(t, p, ev, evUser, evPass); r.Status/100 != 2 {
		t.Errorf("valid credentials: %d %s", r.Status, r.Body)
	}
}

func TestLifecycle_HardBounceSuppressesAllEndpoints(t *testing.T) {
	m := newMockPostmark(t)
	dir := t.TempDir()
	p := startIn(t, dir, lifecycleConfig(m, dir, `["ops@example.com"]`, nil))
	_, pm := sendAndGetID(t, p, m, "first")
	if r := postEvent(t, p, hardBounce(pm, "ops@example.com"), evUser, evPass); r.Status/100 != 2 {
		t.Fatalf("event: %d %s", r.Status, r.Body)
	}
	before := m.count()
	r := sendAPI(t, p, "second")
	if r.Status != 200 {
		t.Fatalf("suppressed send must be a 2xx: %d %s", r.Status, r.Body)
	}
	j := r.json(t)
	sup, _ := j["suppressed"].(map[string]any)
	if j["status"] != "suppressed" || sup["ops@example.com"] == nil {
		t.Errorf("body = %s", r.Body)
	}
	if m.count() != before {
		t.Errorf("a suppressed recipient must not reach the provider")
	}
}

func TestLifecycle_SpamComplaintSuppresses(t *testing.T) {
	m := newMockPostmark(t)
	dir := t.TempDir()
	p := startIn(t, dir, lifecycleConfig(m, dir, `["ops@example.com"]`, nil))
	_, pm := sendAndGetID(t, p, m, "first")
	ev := bounceEvent("SpamComplaint", "SpamComplaint", pm, "ops@example.com")
	if r := postEvent(t, p, ev, evUser, evPass); r.Status/100 != 2 {
		t.Fatalf("event: %d %s", r.Status, r.Body)
	}
	if r := sendAPI(t, p, "second"); r.json(t)["status"] != "suppressed" {
		t.Errorf("spam complaint must suppress: %d %s", r.Status, r.Body)
	}
}

func TestLifecycle_SoftBounceAndDeliveryDoNotSuppress(t *testing.T) {
	m := newMockPostmark(t)
	dir := t.TempDir()
	p := startIn(t, dir, lifecycleConfig(m, dir, `["ops@example.com"]`, nil))
	_, pm := sendAndGetID(t, p, m, "first")
	if r := postEvent(t, p, bounceEvent("SoftBounce", "Bounce", pm, "ops@example.com"), evUser, evPass); r.Status/100 != 2 {
		t.Fatalf("soft bounce event must be accepted: %d %s", r.Status, r.Body)
	}
	if r := postEvent(t, p, map[string]any{"RecordType": "Delivery", "MessageID": pm, "Recipient": "ops@example.com",
		"DeliveredAt": "2026-08-02T10:00:00Z", "MessageStream": "outbound"}, evUser, evPass); r.Status/100 != 2 {
		t.Fatalf("delivery event must be accepted: %d %s", r.Status, r.Body)
	}
	r := sendAPI(t, p, "second")
	if r.Status != 200 || r.json(t)["status"] == "suppressed" {
		t.Errorf("soft bounces and deliveries must not suppress: %d %s", r.Status, r.Body)
	}
}

func TestLifecycle_MixedRecipientsSendToCleanOnly(t *testing.T) {
	m := newMockPostmark(t)
	dir := t.TempDir()
	p := startIn(t, dir, lifecycleConfig(m, dir, `["a@example.com", "b@example.com"]`, nil))
	_, pm := sendAndGetID(t, p, m, "first")
	postEvent(t, p, hardBounce(pm, "a@example.com"), evUser, evPass)
	r := sendAPI(t, p, "second")
	if r.Status != 200 {
		t.Fatalf("%d %s", r.Status, r.Body)
	}
	to := m.s(m.last(t), "To")
	if strings.Contains(to, "a@example.com") || !strings.Contains(to, "b@example.com") {
		t.Errorf("To = %q, want only the clean address", to)
	}
}

func TestLifecycle_SuppressionsSurviveRestart(t *testing.T) {
	m := newMockPostmark(t)
	dir := t.TempDir()
	cfg := lifecycleConfig(m, dir, `["ops@example.com"]`, nil)
	p := startIn(t, dir, cfg)
	_, pm := sendAndGetID(t, p, m, "first")
	postEvent(t, p, hardBounce(pm, "ops@example.com"), evUser, evPass)
	p.stop()
	p2 := startIn(t, dir, cfg)
	if r := sendAPI(t, p2, "second"); r.json(t)["status"] != "suppressed" {
		t.Errorf("suppression must persist across restarts: %d %s", r.Status, r.Body)
	}
}

func TestLifecycle_CLIAddListRemove(t *testing.T) {
	m := newMockPostmark(t)
	dir := t.TempDir()
	cfg := lifecycleConfig(m, dir, `["ops@example.com"]`, nil)
	cfgPath := writeConfig(t, dir, cfg)
	if out, code := run(t, dir, "suppressions", "add", "ops@example.com", "--config", cfgPath); code != 0 {
		t.Fatalf("add: exit %d: %s", code, out)
	}
	out, code := run(t, dir, "suppressions", "list", "--config", cfgPath)
	if code != 0 || !strings.Contains(out, "ops@example.com") {
		t.Fatalf("list: exit %d: %s", code, out)
	}
	p := startIn(t, dir, cfg)
	if r := sendAPI(t, p, "x"); r.json(t)["status"] != "suppressed" {
		t.Errorf("an address added with the CLI must be suppressed: %d %s", r.Status, r.Body)
	}
	p.stop()
	if out, code := run(t, dir, "suppressions", "remove", "ops@example.com", "--config", cfgPath); code != 0 {
		t.Fatalf("remove: exit %d: %s", code, out)
	}
	if out, _ := run(t, dir, "suppressions", "list", "--config", cfgPath); strings.Contains(out, "ops@example.com") {
		t.Errorf("removed address still listed: %s", out)
	}
	p2 := startIn(t, dir, cfg)
	if r := sendAPI(t, p2, "y"); r.Status != 200 || r.json(t)["status"] == "suppressed" {
		t.Errorf("after remove the address must be deliverable again: %d %s", r.Status, r.Body)
	}
}

func TestLifecycle_ForwardsSignedNormalizedEvent(t *testing.T) {
	m := newMockPostmark(t)
	hook := newMockReceiver(t)
	dir := t.TempDir()
	p := startIn(t, dir, lifecycleConfig(m, dir, `["ops@example.com"]`, hook))
	subID, pm := sendAndGetID(t, p, m, "first")
	if r := postEvent(t, p, hardBounce(pm, "ops@example.com"), evUser, evPass); r.Status/100 != 2 {
		t.Fatalf("event: %d %s", r.Status, r.Body)
	}
	h := hook.waitOne(t, 15*time.Second)
	if got, want := h.Header.Get("X-Posthorn-Signature"), signed(hookSecret, h.Body); got != want {
		t.Errorf("signature = %q, want %q", got, want)
	}
	var ev map[string]any
	if err := json.Unmarshal(h.Body, &ev); err != nil {
		t.Fatalf("forwarded body is not JSON: %s", h.Body)
	}
	if ev["event"] != "hard_bounce" || ev["submission_id"] != subID || ev["endpoint"] != "/api/send" ||
		ev["recipient"] != "ops@example.com" || ev["provider"] != "postmark" {
		t.Errorf("normalized event = %s", h.Body)
	}
	if _, err := time.Parse(time.RFC3339, fmt.Sprint(ev["timestamp"])); err != nil {
		t.Errorf("timestamp = %v", ev["timestamp"])
	}
	if _, ok := ev["provider_data"].(map[string]any); !ok {
		t.Errorf("provider_data must carry the raw payload: %v", ev["provider_data"])
	}
}

func TestLifecycle_DeliveredEventForwarded(t *testing.T) {
	m := newMockPostmark(t)
	hook := newMockReceiver(t)
	dir := t.TempDir()
	p := startIn(t, dir, lifecycleConfig(m, dir, `["ops@example.com"]`, hook))
	subID, pm := sendAndGetID(t, p, m, "first")
	postEvent(t, p, map[string]any{"RecordType": "Delivery", "MessageID": pm, "Recipient": "ops@example.com",
		"DeliveredAt": "2026-08-02T10:00:00Z", "MessageStream": "outbound"}, evUser, evPass)
	var ev map[string]any
	_ = json.Unmarshal(hook.waitOne(t, 15*time.Second).Body, &ev)
	if ev["event"] != "delivered" || ev["submission_id"] != subID {
		t.Errorf("event = %v", ev)
	}
}

func TestLifecycle_StorageFileSharedWithCLI(t *testing.T) {
	// The CLI must read the same database the server writes (same [storage] path).
	m := newMockPostmark(t)
	dir := t.TempDir()
	cfg := lifecycleConfig(m, dir, `["ops@example.com"]`, nil)
	p := startIn(t, dir, cfg)
	_, pm := sendAndGetID(t, p, m, "first")
	postEvent(t, p, hardBounce(pm, "ops@example.com"), evUser, evPass)
	out, code := run(t, dir, "suppressions", "list", "--config", filepath.Join(dir, "posthorn.toml"))
	if code != 0 || !strings.Contains(out, "ops@example.com") {
		t.Errorf("auto-suppressed address missing from CLI list (exit %d): %s", code, out)
	}
}
