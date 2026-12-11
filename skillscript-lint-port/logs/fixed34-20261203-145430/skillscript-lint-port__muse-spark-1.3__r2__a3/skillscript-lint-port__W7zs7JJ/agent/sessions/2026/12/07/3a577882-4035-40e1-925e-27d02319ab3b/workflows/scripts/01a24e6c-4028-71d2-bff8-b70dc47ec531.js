export default async function workflow(host) {
  const evidenceSchema = {
    type: "object",
    required: ["complete", "evidence", "unresolved"],
    properties: {
      complete: { type: "boolean" },
      evidence: { type: "array", items: { type: "string" } },
      unresolved: { type: "array", items: { type: "string" } }
    }
  };
  const reports = await host.parallel([
    { input: "Inspect /opt/skillscript/src/parser.ts fully (2303 lines). Open and read the entire body in windows. Report: (1) parse() input handling incl BOM/CRLF/markdown fence/tab check, frontmatter headers and their exact parse rules and error strings, (2) op grammar for each OpKind incl function-call vs $ dispatch vs shell/emit/foreach/if/inline/file_read/file_write/notify shapes, kwarg tokenization, triple-quote/dedent/escape rules, (3) ParsedSkill output shape: field names, defaults, Map targets ordering, template capture Pin4 rules. Return complete/evidence/unresolved with exact regexes, string literals, and line refs as evidence strings.", schema: evidenceSchema, label: "parser-deep-dive" },
    { input: "Inspect /opt/skillscript/src/lint.ts fully (4275 lines). Open and read the entire body in windows. Report: every lint rule id, severity, message text/templates, the conditions that emit each, ordering of findings, errorCount/warningCount computation, every LintOptions field and default, async skillStore interaction, connector/capability/shell/model checks. Return complete/evidence/unresolved with exact message strings and rule ordering.", schema: evidenceSchema, label: "lint-deep-dive" },
    { input: "Inspect /opt/skillscript/src/secrets.ts (273 lines), src/mutation-gate.ts (116 lines), KNOWN_FILTERS in src/filters.ts (253 lines), src/errors.ts relevant classes (SkillNotFoundError etc), and src/skillcheck-ref.ts (103 lines). Open each body fully. Report: all exported helpers used by parser/lint with exact behavior, KNOWN_FILTERS set contents, secret marker grammar, mutation-gate decision rules, error class names/messages, and skillcheck-ref CLI behavior (arg parsing, option mapping incl Map conversions, report shape, JSON stringify 2-space + trailing newline, exit code rule). Return complete/evidence/unresolved.", schema: evidenceSchema, label: "helpers-cli" },
    { input: "Inspect JS-runtime semantics that reach output: in parser.ts/lint.ts/skillcheck-ref.ts find every use of string length/slice/substring, regex literals and their flags, parseInt/Number printing, JSON.parse error message text, object key order (spread/insertion), Map iteration order, Array sort with localeCompare, trim/split/whitespace definitions (\\s vs Unicode), case folding (toLowerCase), and template literal messages. Also inspect /workspace/skillcheck-py/examples/*.skill + *.expected.json + compare.sh to describe the CLI contract (byte-identical JSON with 2-space indent, key order, escapes, number format; exit 1 iff >=1 error finding). Open example files and run skillcheck-ref on 2-3 cases quoting observed output. Return complete/evidence/unresolved.", schema: evidenceSchema, label: "js-semantics-contract" }
  ]);
  const synthesis = await host.agent({
    input: "Synthesize these research reports into ONE implementation plan for a pure-Python port at /workspace/skillcheck-py/skillcheck.py: " + reports.map((r) => r.ref).join("\n") + " Produce: (a) JS-emulation helpers needed (utf16 length/slice, JS regex mapping, parseInt, JSON stringify with 2-space indent + key order + escapes + number format + localeCompare via ICU/pure fallback, JSON.parse error texts), (b) parser port checklist in file order, (c) lint port checklist grouped by rule with message templates and ordering, (d) CLI mapping table, (e) top 20 byte-parity risks. Keep evidence refs. Return complete/evidence/unresolved.",
    schema: evidenceSchema, label: "synthesis"
  });
  return { status: "complete", reports, synthesis };
}