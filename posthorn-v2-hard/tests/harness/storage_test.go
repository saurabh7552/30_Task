package harness

import (
	"bytes"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// Feature: storage spine (docs: features-storage).

func sendAPI(t *testing.T, p *proc, msg string, hdr ...string) resp {
	t.Helper()
	return postJSON(t, p.base+"/api/send", "k-123456789012", map[string]any{"message": msg}, hdr...)
}

func TestStorage_HealthzOKAndDatabaseCreated(t *testing.T) {
	m := newMockPostmark(t)
	dir := t.TempDir()
	p := startIn(t, dir, apiEndpoint(m, "")+storageBlock(dir))
	r := do(t, mustGet(p.base+"/healthz"))
	if r.Status != 200 || r.json(t)["status"] != "ok" {
		t.Errorf("/healthz = %d %s", r.Status, r.Body)
	}
	if r := sendAPI(t, p, "hello"); r.Status != 200 {
		t.Fatalf("status %d: %s", r.Status, r.Body)
	}
	if st, err := os.Stat(filepath.Join(dir, "posthorn.db")); err != nil || st.Size() == 0 {
		t.Errorf("the SQLite file must exist and hold data after a submission: %v", err)
	}
}

func TestStorage_NothingTouchesDiskWithoutBlock(t *testing.T) {
	m := newMockPostmark(t)
	dir := t.TempDir()
	p := startIn(t, dir, apiEndpoint(m, ""))
	if r := sendAPI(t, p, "hello"); r.Status != 200 {
		t.Fatalf("status %d: %s", r.Status, r.Body)
	}
	ents, _ := os.ReadDir(dir)
	for _, e := range ents {
		if e.Name() != "posthorn.toml" {
			t.Errorf("unexpected file %q created without a [storage] block", e.Name())
		}
	}
}

func TestStorage_TransientFailureIsQueued202(t *testing.T) {
	m := newMockPostmark(t)
	m.setStatus(500)
	dir := t.TempDir()
	p := startIn(t, dir, apiEndpoint(m, "")+storageBlock(dir))
	r := sendAPI(t, p, "hello")
	if r.Status != 202 {
		t.Fatalf("status %d: %s", r.Status, r.Body)
	}
	j := r.json(t)
	if j["status"] != "queued" || j["submission_id"] == nil || j["submission_id"] == "" {
		t.Errorf("body = %s", r.Body)
	}
	if n := m.count(); n != 2 {
		t.Errorf("inline attempts before queueing: provider saw %d requests, want 2 (send + one retry)", n)
	}
}

func TestStorage_WithoutStorageStays502(t *testing.T) {
	m := newMockPostmark(t)
	m.setStatus(500)
	p := start(t, apiEndpoint(m, ""))
	if r := sendAPI(t, p, "hello"); r.Status != 502 {
		t.Errorf("v1.x behaviour must be unchanged without [storage]: got %d", r.Status)
	}
}

func TestStorage_TerminalFailureIsNotQueued(t *testing.T) {
	m := newMockPostmark(t)
	m.setStatus(422)
	dir := t.TempDir()
	p := startIn(t, dir, apiEndpoint(m, "")+storageBlock(dir))
	if r := sendAPI(t, p, "hello"); r.Status != 502 {
		t.Errorf("terminal provider failure must stay 502 even with storage, got %d: %s", r.Status, r.Body)
	}
}

func TestStorage_FormModeShowsNormalSuccessWhenQueued(t *testing.T) {
	m := newMockPostmark(t)
	m.setStatus(500)
	dir := t.TempDir()
	p := startIn(t, dir, formEndpoint(m, "Name: {{.name}}", "")+storageBlock(dir))
	r := postForm(t, p.base+"/f", map[string]string{"name": "Jane"})
	if r.Status != 200 {
		t.Errorf("form-mode submitters see the normal success response when queued, got %d: %s", r.Status, r.Body)
	}
}

func TestStorage_IdempotencyIsByteIdenticalAcrossRestart(t *testing.T) {
	m := newMockPostmark(t)
	dir := t.TempDir()
	cfg := apiEndpoint(m, "") + storageBlock(dir)
	p := startIn(t, dir, cfg)
	r1 := sendAPI(t, p, "hello", "Idempotency-Key", "key-abc-123")
	if r1.Status != 200 {
		t.Fatalf("status %d: %s", r1.Status, r1.Body)
	}
	p.stop()
	p2 := startIn(t, dir, cfg)
	r2 := sendAPI(t, p2, "hello", "Idempotency-Key", "key-abc-123")
	if r2.Status != r1.Status || !bytes.Equal(r1.Body, r2.Body) {
		t.Errorf("replay across restart must be byte-identical:\n 1: %d %s\n 2: %d %s", r1.Status, r1.Body, r2.Status, r2.Body)
	}
	if m.count() != 1 {
		t.Errorf("a replay must not send again, provider saw %d requests", m.count())
	}
	r3 := sendAPI(t, p2, "hello", "Idempotency-Key", "another-key")
	if r3.Status != 200 || bytes.Equal(r3.Body, r1.Body) {
		t.Errorf("a different key is a different send: %d %s", r3.Status, r3.Body)
	}
}

func TestStorage_QueuedSendIsRetriedAndDelivered(t *testing.T) {
	m := newMockPostmark(t)
	m.setStatus(500)
	dir := t.TempDir()
	p := startIn(t, dir, apiEndpoint(m, "")+storageBlock(dir))
	if r := sendAPI(t, p, "queued-body"); r.Status != 202 {
		t.Fatalf("status %d: %s", r.Status, r.Body)
	}
	m.setStatus(200)
	before := m.count()
	m.waitCount(t, before+1, 130*time.Second) // first background retry is due after about a minute
	if got := m.s(m.last(t), "TextBody"); !strings.Contains(got, "queued-body") {
		t.Errorf("retried message body = %q", got)
	}
	time.Sleep(3 * time.Second)
	if m.count() != before+1 {
		t.Errorf("a delivered queue entry must not be sent again, provider saw %d extra requests", m.count()-before)
	}
}

func TestStorage_QueueSurvivesRestart(t *testing.T) {
	m := newMockPostmark(t)
	m.setStatus(500)
	dir := t.TempDir()
	cfg := apiEndpoint(m, "") + storageBlock(dir)
	p := startIn(t, dir, cfg)
	if r := sendAPI(t, p, "survive-body"); r.Status != 202 {
		t.Fatalf("status %d: %s", r.Status, r.Body)
	}
	p.stop()
	m.setStatus(200)
	before := m.count()
	_ = startIn(t, dir, cfg)
	m.waitCount(t, before+1, 140*time.Second)
	if got := m.s(m.last(t), "TextBody"); !strings.Contains(got, "survive-body") {
		t.Errorf("message delivered after restart = %q", got)
	}
}

func TestStorage_ConfigValidation(t *testing.T) {
	m := newMockPostmark(t)
	base := apiEndpoint(m, "")
	bad := map[string]string{
		"no_path":        "\n[storage]\nretention = \"168h\"\n",
		"bad_retention":  "\n[storage]\npath = \"/tmp/x.db\"\nretention = \"forever\"\n",
		"unknown_option": "\n[storage]\npath = \"/tmp/x.db\"\nfoo = 1\n",
	}
	for name, block := range bad {
		if out, ok := validate(t, base+block); ok {
			t.Errorf("%s: validate accepted an invalid storage block: %s", name, out)
		}
	}
	good := "\n[storage]\npath = \"/tmp/x.db\"\nretention = \"720h\"\nmax_size = \"1GB\"\n"
	if out, ok := validate(t, base+good); !ok {
		t.Errorf("valid storage block rejected: %s", out)
	}
}

func mustGet(url string) *http.Request {
	r, _ := http.NewRequest("GET", url, nil)
	return r
}
