package harness

import (
	"strings"
	"testing"
)

// Feature: HTML bodies (docs: features-html-body).

func TestHTML_SendsBothParts(t *testing.T) {
	m := newMockPostmark(t)
	p := start(t, formEndpoint(m, "<p>Hello <b>{{.name}}</b></p>", `body_format = "html"`))
	r := postForm(t, p.base+"/f", map[string]string{"name": "Jane"})
	if r.Status != 200 {
		t.Fatalf("status %d: %s", r.Status, r.Body)
	}
	got := m.last(t)
	if !strings.Contains(m.s(got, "HtmlBody"), "<p>Hello <b>Jane</b></p>") {
		t.Errorf("HtmlBody = %q", m.s(got, "HtmlBody"))
	}
	txt := m.s(got, "TextBody")
	if !strings.Contains(txt, "Hello Jane") || strings.Contains(txt, "<") {
		t.Errorf("TextBody should be derived plain text, got %q", txt)
	}
}

func TestHTML_SubmitterInputIsEscaped(t *testing.T) {
	m := newMockPostmark(t)
	p := start(t, formEndpoint(m, "<p>{{.name}}</p>", `body_format = "html"`))
	r := postForm(t, p.base+"/f", map[string]string{"name": `<script>alert(1)</script>`})
	if r.Status != 200 {
		t.Fatalf("status %d: %s", r.Status, r.Body)
	}
	h := m.s(m.last(t), "HtmlBody")
	if strings.Contains(h, "<script>") || !strings.Contains(h, "&lt;script&gt;") {
		t.Errorf("submitter markup must be inert, HtmlBody = %q", h)
	}
}

func TestHTML_AttributeContextEscaped(t *testing.T) {
	m := newMockPostmark(t)
	p := start(t, formEndpoint(m, `<a href="https://x.example/?q={{.name}}" title="{{.name}}">go</a>`, `body_format = "html"`))
	r := postForm(t, p.base+"/f", map[string]string{"name": `"><img src=x onerror=1>`})
	if r.Status != 200 {
		t.Fatalf("status %d: %s", r.Status, r.Body)
	}
	h := m.s(m.last(t), "HtmlBody")
	if strings.Contains(h, "<img") || strings.Contains(h, `title=""><`) {
		t.Errorf("attribute context not escaped: %q", h)
	}
}

func TestHTML_TextDerivedLinksAndLists(t *testing.T) {
	m := newMockPostmark(t)
	body := `<h1>Welcome</h1><p>Visit <a href="https://x.example/start">Get started</a></p><ul><li>one</li><li>two</li></ul><style>p{color:red}</style>`
	p := start(t, formEndpoint(m, body, `body_format = "html"`))
	if r := postForm(t, p.base+"/f", map[string]string{"name": "Jane"}); r.Status != 200 {
		t.Fatalf("status %d: %s", r.Status, r.Body)
	}
	txt := m.s(m.last(t), "TextBody")
	for _, want := range []string{"Welcome", "Get started (https://x.example/start)", "- one", "- two"} {
		if !strings.Contains(txt, want) {
			t.Errorf("derived text missing %q:\n%s", want, txt)
		}
	}
	if strings.Contains(txt, "color:red") || strings.Contains(txt, "<") {
		t.Errorf("derived text kept markup or styles:\n%s", txt)
	}
}

func TestHTML_TextBodyOverride(t *testing.T) {
	m := newMockPostmark(t)
	p := start(t, formEndpoint(m, "<p>Hi {{.name}}</p>", `body_format = "html"
text_body = "Plain hello {{.name}}"`))
	if r := postForm(t, p.base+"/f", map[string]string{"name": "Jane"}); r.Status != 200 {
		t.Fatalf("status %d: %s", r.Status, r.Body)
	}
	got := m.last(t)
	if m.s(got, "TextBody") != "Plain hello Jane" {
		t.Errorf("TextBody = %q", m.s(got, "TextBody"))
	}
	if !strings.Contains(m.s(got, "HtmlBody"), "<p>Hi Jane</p>") {
		t.Errorf("HtmlBody = %q", m.s(got, "HtmlBody"))
	}
}

func TestHTML_DefaultFormatUnchanged(t *testing.T) {
	m := newMockPostmark(t)
	p := start(t, formEndpoint(m, "Name: {{.name}} <b>", ``))
	if r := postForm(t, p.base+"/f", map[string]string{"name": "Jane"}); r.Status != 200 {
		t.Fatalf("status %d: %s", r.Status, r.Body)
	}
	got := m.last(t)
	if m.s(got, "HtmlBody") != "" {
		t.Errorf("text endpoints must not send an HTML part, got %q", m.s(got, "HtmlBody"))
	}
	if !strings.Contains(m.s(got, "TextBody"), "Name: Jane <b>") {
		t.Errorf("TextBody = %q", m.s(got, "TextBody"))
	}
}

func TestHTML_InvalidBodyFormatRejected(t *testing.T) {
	m := newMockPostmark(t)
	if out, ok := validate(t, formEndpoint(m, "x", `body_format = "markdown"`)); ok {
		t.Errorf("validate accepted body_format = markdown: %s", out)
	}
}

func TestHTML_StaticHTMLWithoutVariables(t *testing.T) {
	m := newMockPostmark(t)
	p := start(t, formEndpoint(m, "<p>Thanks! We got your message.</p>", `body_format = "html"`))
	if r := postForm(t, p.base+"/f", map[string]string{"name": "Jane"}); r.Status != 200 {
		t.Fatalf("status %d: %s", r.Status, r.Body)
	}
	got := m.last(t)
	if !strings.Contains(m.s(got, "HtmlBody"), "<p>Thanks! We got your message.</p>") ||
		!strings.Contains(m.s(got, "TextBody"), "Thanks! We got your message.") {
		t.Errorf("html=%q text=%q", m.s(got, "HtmlBody"), m.s(got, "TextBody"))
	}
}
