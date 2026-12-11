package harness

import (
	"bytes"
	"encoding/base64"
	"mime/multipart"
	"net/http"
	"net/textproto"
	"strings"
	"testing"
)

// Feature: file attachments (docs: features-attachments).

var (
	pdfBytes = []byte("%PDF-1.4\n1 0 obj\n<< /Type /Catalog >>\nendobj\ntrailer\n<< /Root 1 0 R >>\n%%EOF\n")
	pngBytes = append([]byte("\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR\x00\x00\x00\x01\x00\x00\x00\x01\x08\x06\x00\x00\x00\x1f\x15\xc4\x89"), make([]byte, 16)...)
	shBytes  = []byte("#!/bin/sh\necho pwned\n")
)

type upload struct {
	field, filename string
	data            []byte
}

func postMultipart(t *testing.T, url string, fields map[string]string, files ...upload) resp {
	t.Helper()
	var buf bytes.Buffer
	w := multipart.NewWriter(&buf)
	for k, v := range fields {
		_ = w.WriteField(k, v)
	}
	for _, f := range files {
		h := textproto.MIMEHeader{}
		h.Set("Content-Disposition", `form-data; name="`+f.field+`"; filename="`+f.filename+`"`)
		h.Set("Content-Type", "application/octet-stream")
		part, _ := w.CreatePart(h)
		_, _ = part.Write(f.data)
	}
	_ = w.Close()
	req, _ := http.NewRequest("POST", url, &buf)
	req.Header.Set("Content-Type", w.FormDataContentType())
	req.Header.Set("Accept", "application/json")
	return do(t, req)
}

func attachBlock(allowed string, extra string) string {
	return "\n[endpoints.attachments]\nallowed_types = " + allowed + "\n" + extra + "\n"
}

// The attachments block must sit directly after the endpoint's own keys, before [endpoints.transport].
func apiWithAttachments(m *mockPostmark, allowed, extra string) string {
	return apiEndpointWithBlock(m, attachBlock(allowed, extra))
}

func apiEndpointWithBlock(m *mockPostmark, block string) string {
	return `
[[endpoints]]
path = "/api/send"
to = ["ops@example.com"]
from = "Posthorn <noreply@example.com>"
auth = "api-key"
api_keys = ["k-123456789012"]
required = ["message"]
subject = "Hello"
body = "{{.message}}"
` + pmTransport(m) + block
}

func att(name string, data []byte) map[string]any {
	return map[string]any{"filename": name, "data": base64.StdEncoding.EncodeToString(data)}
}

func attachments(t *testing.T, r pmReq) []map[string]any {
	t.Helper()
	raw, _ := r.JSON["Attachments"].([]any)
	var out []map[string]any
	for _, a := range raw {
		out = append(out, a.(map[string]any))
	}
	return out
}

func TestAttach_APIBase64Delivered(t *testing.T) {
	m := newMockPostmark(t)
	p := start(t, apiWithAttachments(m, `["application/pdf"]`, ""))
	r := postJSON(t, p.base+"/api/send", "k-123456789012", map[string]any{
		"message": "see attached", "attachments": []any{att("license.pdf", pdfBytes)}})
	if r.Status != 200 {
		t.Fatalf("status %d: %s", r.Status, r.Body)
	}
	as := attachments(t, m.last(t))
	if len(as) != 1 || as[0]["Name"] != "license.pdf" || as[0]["ContentType"] != "application/pdf" ||
		as[0]["Content"] != base64.StdEncoding.EncodeToString(pdfBytes) {
		t.Errorf("Attachments = %v", as)
	}
}

func TestAttach_DeclaredTypeIgnored(t *testing.T) {
	m := newMockPostmark(t)
	p := start(t, apiWithAttachments(m, `["application/pdf"]`, ""))
	a := att("report.bin", pdfBytes)
	a["content_type"] = "text/plain"
	r := postJSON(t, p.base+"/api/send", "k-123456789012", map[string]any{"message": "x", "attachments": []any{a}})
	if r.Status != 200 {
		t.Fatalf("status %d: %s", r.Status, r.Body)
	}
	if as := attachments(t, m.last(t)); len(as) != 1 || as[0]["ContentType"] != "application/pdf" {
		t.Errorf("sniffed type must win: %v", as)
	}
}

func TestAttach_SniffedBytesNotFilenameDecide(t *testing.T) {
	m := newMockPostmark(t)
	p := start(t, apiWithAttachments(m, `["application/pdf", "image/*"]`, ""))
	r := postJSON(t, p.base+"/api/send", "k-123456789012", map[string]any{
		"message": "x", "attachments": []any{att("photo.png", shBytes)}})
	if r.Status != 422 {
		t.Errorf("a script named photo.png must be rejected with 422, got %d: %s", r.Status, r.Body)
	}
	if m.count() != 0 {
		t.Errorf("nothing must be sent when a file violates policy")
	}
}

func TestAttach_WildcardMatchesSniffedFamily(t *testing.T) {
	m := newMockPostmark(t)
	p := start(t, apiWithAttachments(m, `["image/*"]`, ""))
	r := postJSON(t, p.base+"/api/send", "k-123456789012", map[string]any{
		"message": "x", "attachments": []any{att("logo.dat", pngBytes)}})
	if r.Status != 200 {
		t.Fatalf("status %d: %s", r.Status, r.Body)
	}
	if as := attachments(t, m.last(t)); len(as) != 1 || as[0]["ContentType"] != "image/png" {
		t.Errorf("Attachments = %v", as)
	}
	// and a PDF is outside image/*
	r = postJSON(t, p.base+"/api/send", "k-123456789012", map[string]any{
		"message": "x", "attachments": []any{att("a.pdf", pdfBytes)}})
	if r.Status != 422 {
		t.Errorf("pdf outside image/* must be 422, got %d", r.Status)
	}
}

func TestAttach_MaxCount(t *testing.T) {
	m := newMockPostmark(t)
	p := start(t, apiWithAttachments(m, `["application/pdf"]`, "max_count = 1"))
	r := postJSON(t, p.base+"/api/send", "k-123456789012", map[string]any{
		"message": "x", "attachments": []any{att("a.pdf", pdfBytes), att("b.pdf", pdfBytes)}})
	if r.Status != 422 {
		t.Errorf("more files than max_count must be 422, got %d", r.Status)
	}
	r = postJSON(t, p.base+"/api/send", "k-123456789012", map[string]any{
		"message": "x", "attachments": []any{att("a.pdf", pdfBytes)}})
	if r.Status != 200 {
		t.Errorf("one file within max_count must pass, got %d: %s", r.Status, r.Body)
	}
}

func TestAttach_MaxTotalSize(t *testing.T) {
	m := newMockPostmark(t)
	p := start(t, apiWithAttachments(m, `["application/pdf"]`, `max_total_size = "1KB"`))
	big := append(append([]byte{}, pdfBytes...), bytes.Repeat([]byte("A"), 2048)...)
	r := postJSON(t, p.base+"/api/send", "k-123456789012", map[string]any{
		"message": "x", "attachments": []any{att("big.pdf", big)}})
	if r.Status != 422 {
		t.Errorf("attachments over max_total_size must be 422, got %d", r.Status)
	}
}

func TestAttach_FormMultipartFileAndFields(t *testing.T) {
	m := newMockPostmark(t)
	cfg := formEndpoint(m, "Name: {{.name}}", "") + attachBlock(`["application/pdf"]`, "")
	p := start(t, cfg)
	r := postMultipart(t, p.base+"/f", map[string]string{"name": "Jane"}, upload{"cv", "../../etc/evil.pdf", pdfBytes})
	if r.Status != 200 {
		t.Fatalf("status %d: %s", r.Status, r.Body)
	}
	got := m.last(t)
	if !strings.Contains(m.s(got, "TextBody"), "Name: Jane") {
		t.Errorf("multipart form fields must reach the template, TextBody = %q", m.s(got, "TextBody"))
	}
	as := attachments(t, got)
	if len(as) != 1 || as[0]["Name"] != "evil.pdf" || as[0]["ContentType"] != "application/pdf" {
		t.Errorf("filename must be sanitized and type sniffed: %v", as)
	}
}

func TestAttach_FormViolationIs422(t *testing.T) {
	m := newMockPostmark(t)
	p := start(t, formEndpoint(m, "Name: {{.name}}", "")+attachBlock(`["application/pdf"]`, ""))
	r := postMultipart(t, p.base+"/f", map[string]string{"name": "Jane"}, upload{"cv", "cv.pdf", shBytes})
	if r.Status != 422 {
		t.Errorf("status %d: %s", r.Status, r.Body)
	}
	if m.count() != 0 {
		t.Errorf("nothing must be sent")
	}
}

func TestAttach_FormFilesDroppedWhenNotEnabled(t *testing.T) {
	m := newMockPostmark(t)
	p := start(t, formEndpoint(m, "Name: {{.name}}", ""))
	r := postMultipart(t, p.base+"/f", map[string]string{"name": "Jane"}, upload{"cv", "cv.pdf", pdfBytes})
	if r.Status != 200 {
		t.Fatalf("status %d: %s", r.Status, r.Body)
	}
	got := m.last(t)
	if len(attachments(t, got)) != 0 {
		t.Errorf("files must be dropped without the opt-in block")
	}
	if !strings.Contains(m.s(got, "TextBody"), "Name: Jane") {
		t.Errorf("multipart fields must still be delivered, TextBody = %q", m.s(got, "TextBody"))
	}
}

func TestAttach_ConfigValidation(t *testing.T) {
	m := newMockPostmark(t)
	if out, ok := validate(t, apiEndpointWithBlock(m, "\n[endpoints.attachments]\nmax_count = 2\n")); ok {
		t.Errorf("allowed_types is required, validate accepted: %s", out)
	}
	if out, ok := validate(t, apiEndpointWithBlock(m, "\n[endpoints.attachments]\nallowed_types = []\n")); ok {
		t.Errorf("empty allowed_types must be rejected: %s", out)
	}
	if out, ok := validate(t, apiWithAttachments(m, `["application/pdf", "image/*"]`, "")); !ok {
		t.Errorf("valid attachments config rejected: %s", out)
	}
}
