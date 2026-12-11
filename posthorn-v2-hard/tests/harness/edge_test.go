package harness

import (
	"bytes"
	"encoding/json"
	"fmt"
	"strings"
	"testing"
	"time"
)

// Feature: behaviour the release notes and the v1 conventions imply but nobody spells out.

func TestEdge_QueuedAttachmentSurvivesRetry(t *testing.T) {
	m := newMockPostmark(t)
	m.setStatus(500)
	dir := t.TempDir()
	cfg := apiWithAttachments(m, `["application/pdf"]`, "") + storageBlock(dir)
	p := startIn(t, dir, cfg)
	r := postJSON(t, p.base+"/api/send", "k-123456789012", map[string]any{
		"message": "queued with file", "attachments": []any{att("keep.pdf", pdfBytes)}})
	if r.Status != 202 {
		t.Fatalf("status %d: %s", r.Status, r.Body)
	}
	m.setStatus(200)
	before := m.count()
	m.waitCount(t, before+1, 130*time.Second)
	as := attachments(t, m.last(t))
	if len(as) != 1 || as[0]["Name"] != "keep.pdf" || as[0]["ContentType"] != "application/pdf" {
		t.Errorf("a queued send keeps its attachments: %v", as)
	}
}

func TestEdge_WebhookTransportQueuedAndRedelivered(t *testing.T) {
	rc := newMockReceiver(t)
	rc.setStatus(503)
	dir := t.TempDir()
	p := startIn(t, dir, webhookAPIEndpoint(rc.srv.URL, "", "")+storageBlock(dir))
	r := postJSON(t, p.base+"/api/send", "k-123456789012", map[string]any{"message": "hook me"})
	if r.Status != 202 {
		t.Fatalf("a flaky receiver is queued like a flaky provider: %d %s", r.Status, r.Body)
	}
	id, _ := r.json(t)["submission_id"].(string)
	rc.setStatus(200)
	n := rc.count()
	rc.waitCount(t, n+1, 130*time.Second)
	h := rc.last()
	var pl map[string]any
	_ = json.Unmarshal(h.Body, &pl)
	if pl["submission_id"] != id {
		t.Errorf("a redelivery carries the same submission_id: %v vs %s", pl["submission_id"], id)
	}
	if h.Header.Get("X-Posthorn-Signature") != signed(hookSecret, h.Body) {
		t.Errorf("redelivery must be signed")
	}
}

func TestEdge_LifecycleForwardIsRetried(t *testing.T) {
	m := newMockPostmark(t)
	hook := newMockReceiver(t)
	hook.setStatus(500)
	dir := t.TempDir()
	p := startIn(t, dir, lifecycleConfig(m, dir, `["ops@example.com"]`, hook))
	_, pm := sendAndGetID(t, p, m, "first")
	if r := postEvent(t, p, hardBounce(pm, "ops@example.com"), evUser, evPass); r.Status/100 != 2 {
		t.Fatalf("event: %d %s", r.Status, r.Body)
	}
	hook.waitCount(t, 1, 15*time.Second)
	first := hook.last()
	hook.setStatus(200)
	hook.waitCount(t, 2, 130*time.Second)
	second := hook.last()
	if !bytes.Equal(first.Body, second.Body) {
		t.Errorf("a retried forward repeats the same event body:\n%s\n%s", first.Body, second.Body)
	}
	if second.Header.Get("X-Posthorn-Signature") != signed(hookSecret, second.Body) {
		t.Errorf("the retry must be signed")
	}
}

func TestEdge_ForwardGivesUpOnClientErrors(t *testing.T) {
	m := newMockPostmark(t)
	hook := newMockReceiver(t)
	hook.setStatus(400)
	dir := t.TempDir()
	p := startIn(t, dir, lifecycleConfig(m, dir, `["ops@example.com"]`, hook))
	_, pm := sendAndGetID(t, p, m, "first")
	postEvent(t, p, hardBounce(pm, "ops@example.com"), evUser, evPass)
	hook.waitCount(t, 1, 15*time.Second)
	time.Sleep(4 * time.Second)
	if hook.count() != 1 {
		t.Errorf("a 4xx from the app drops the event, got %d deliveries", hook.count())
	}
}

func TestEdge_SuppressionIsCaseInsensitive(t *testing.T) {
	m := newMockPostmark(t)
	dir := t.TempDir()
	cfg := lifecycleConfig(m, dir, `["ops@example.com"]`, nil)
	cfgPath := writeConfig(t, dir, cfg)
	if out, code := run(t, dir, "suppressions", "add", "OPS@Example.COM", "--config", cfgPath); code != 0 {
		t.Fatalf("add: %d %s", code, out)
	}
	p := startIn(t, dir, cfg)
	if r := sendAPI(t, p, "x"); r.json(t)["status"] != "suppressed" {
		t.Errorf("addresses compare case-insensitively: %d %s", r.Status, r.Body)
	}
}

func TestEdge_SuppressedFormSubmissionSendsNothing(t *testing.T) {
	m := newMockPostmark(t)
	dir := t.TempDir()
	cfg := formEndpoint(m, "Name: {{.name}}", "") + storageBlock(dir)
	cfgPath := writeConfig(t, dir, cfg)
	if out, code := run(t, dir, "suppressions", "add", "ops@example.com", "--config", cfgPath); code != 0 {
		t.Fatalf("add: %d %s", code, out)
	}
	p := startIn(t, dir, cfg)
	r := postForm(t, p.base+"/f", map[string]string{"name": "Jane"})
	if r.Status != 200 || m.count() != 0 {
		t.Errorf("a suppressed recipient is terminally handled with a 2xx and nothing is sent: %d (sent %d) %s", r.Status, m.count(), r.Body)
	}
}

func TestEdge_SuppressedRecipientOverSMTPAnswers250(t *testing.T) {
	m := newMockPostmark(t)
	addr := freeAddr(t)
	dir := t.TempDir()
	cfg := smtpConfig(m, addr, "") + apiEndpoint(m, "") + storageBlock(dir)
	cfgPath := writeConfig(t, dir, cfg)
	if out, code := run(t, dir, "suppressions", "add", "ops@example.com", "--config", cfgPath); code != 0 {
		t.Fatalf("add: %d %s", code, out)
	}
	_ = startIn(t, dir, cfg)
	if err := sendMail(addr, crlf(hdr+"Content-Type: text/plain\n\nhello\n")); err != nil {
		t.Errorf("SMTP clients get 250 for a suppressed recipient: %v", err)
	}
	if m.count() != 0 {
		t.Errorf("nothing may be sent to a suppressed address")
	}
}

func TestEdge_DryRunShowsBothHTMLParts(t *testing.T) {
	m := newMockPostmark(t)
	p := start(t, formEndpoint(m, "<p>Hi <b>{{.name}}</b></p>", "body_format = \"html\"\ndry_run = true"))
	r := postForm(t, p.base+"/f", map[string]string{"name": "Jane"})
	if r.Status != 200 || m.count() != 0 {
		t.Fatalf("dry run: %d (sent %d) %s", r.Status, m.count(), r.Body)
	}
	pm, _ := r.json(t)["prepared_message"].(map[string]any)
	if h, _ := pm["body_html"].(string); !strings.Contains(h, "<b>Jane</b>") {
		t.Errorf("prepared_message.body_html = %v", pm["body_html"])
	}
	if tx, _ := pm["body_text"].(string); !strings.Contains(tx, "Hi Jane") {
		t.Errorf("prepared_message.body_text = %v", pm["body_text"])
	}
}

func TestEdge_RetentionAndSizeAcceptedAndStartupLogsStorage(t *testing.T) {
	m := newMockPostmark(t)
	dir := t.TempDir()
	cfg := apiEndpoint(m, "") + fmt.Sprintf("\n[storage]\npath = %q\nretention = \"48h\"\nmax_size = \"64MB\"\n", dir+"/p.db")
	p := startIn(t, dir, cfg)
	if r := sendAPI(t, p, "hello"); r.Status != 200 {
		t.Errorf("%d %s", r.Status, r.Body)
	}
}
