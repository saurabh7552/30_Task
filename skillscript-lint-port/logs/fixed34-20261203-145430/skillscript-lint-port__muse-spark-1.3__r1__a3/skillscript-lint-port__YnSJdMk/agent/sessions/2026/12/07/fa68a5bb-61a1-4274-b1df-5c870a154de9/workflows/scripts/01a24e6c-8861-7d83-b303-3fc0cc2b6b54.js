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
  const notesFor = (result, scope) => typeof result?.notes === "string" && result.notes.trim()
    ? [{ source: scope, ref: result.ref, value: result.notes }] : [];
  const synthesisNotes = [];
  const compact = (result, scope) => {
    const failed = result === null || result.error_kind;
    const data = !failed && result.data && typeof result.data === "object" ? result.data : null;
    const evidence = !failed && Array.isArray(data?.evidence) ? data.evidence.filter(Boolean) : [];
    const declared = !failed && Array.isArray(data?.unresolved) ? data.unresolved.filter(Boolean) : [];
    const complete = data?.complete === true && evidence.length > 0 && declared.length === 0;
    return { scope, ref: result?.ref ?? null, complete, evidence,
      notes: notesFor(result, scope),
      unresolved: complete ? [] : (declared.length ? declared : [`${scope}: missing complete evidence result`]) };
  };
  const reports = await host.parallel([
    { input: "Research /opt/skillscript/src/parser.ts implementation. Open and read the body in chunks (lines 1-2303). Report: (1) parse() entry flow including BOM/CRLF/Markdown-fence handling, frontmatter headers and their exact names/casing, target/op grammar, indent rules, tab errors; (2) every exported helper used by lint (tokenizeKeywordArgs, processSetValue, dedentTripleQuoteBody, interpretDoubleQuotedEscapes, extractSkillFromMarkdown, RESERVED_ENVELOPE_FIELDS) with exact regexes and error strings; (3) ParsedSkill/ParsedSkillOp field names, defaults, and key order as emitted; (4) parseErrors strings verbatim. Return {complete, evidence (each a short factual line with file:line), unresolved}.", schema: evidenceSchema, label: "parser-research" },
    { input: "Research /opt/skillscript/src/lint.ts orchestration + options. Open and read lines 1-400 and 3900-4275. Report: (1) LintOptions fields and how skillcheck-ref.ts maps each OPTIONS.json key (callSite, enableUnsafeShell, mcpConnectorNames, mcpConnectorAllowedTools, mcpConnectorToolSchemas, connectorConfigErrors, agentConnectorNames, localModelAliases, localModelsAvailable, bareArrayReturnTools, shellAllowlist, capabilities, skillStore fixture incl. error path and SkillNotFoundError shape); (2) lint()/lintSync() flow: parse call, rule registry order (rule ids in order), how findings are collected/sorted/counted, LintResult field order; (3) formatLintResult/listRules behavior if it affects output. Return {complete, evidence, unresolved}.", schema: evidenceSchema, label: "lint-orchestration" },
    { input: "Research /opt/skillscript/src/lint.ts rules part 1. Open and read lines 400-2200. Enumerate each rule id, severity, and exact check logic + verbatim message/remediation templates and extras keys. Cover roughly the first half of RULES in file order. Return {complete, evidence (one line per rule with file:line + trigger + message template), unresolved (any rule you could not cover)}. Be exhaustive over your span.", schema: evidenceSchema, label: "lint-rules-1" },
    { input: "Research /opt/skillscript/src/lint.ts rules part 2. Open and read lines 2200-3900. Enumerate each rule id, severity, exact check logic + verbatim message/remediation templates and extras keys for the second half of RULES in file order. Return {complete, evidence, unresolved}. Be exhaustive over your span.", schema: evidenceSchema, label: "lint-rules-2" },
    { input: "Research JS-runtime semantics that reach stdout for this port. Inspect: (1) /opt/skillscript/src/skillcheck-ref.ts JSON report construction (spread order of parsed incl. targets Map->array, lint result, JSON.stringify 2-space + trailing newline); (2) Node JSON.stringify exact behaviors needed: 2-space indent, key order preservation, string escaping (incl. lone surrogates from non-BMP? no—how JS strings hold them), number formatting (NaN/Infinity/-0, exponents), null/undefined/array handling; (3) JSON.parse error message texts thrown for malformed literals (relevant to parser/lint JSON handling); (4) String.prototype.localeCompare ordering used by lint (which rules sort, with what options); (5) UTF-16 length/slice semantics, JS regex vs Python re differences for the patterns used, \\s whitespace set, parseInt/Number() coercion. Ground each claim in the actual source lines you read (parser.ts/lint.ts/secrets.ts/mutation-gate.ts/filters.ts). Return {complete, evidence, unresolved}.", schema: evidenceSchema, label: "js-semantics" }
  ]);
  const compacts = reports.map((r, i) => compact(r, `primary-${i}`));
  const open = compacts.flatMap((c) => c.unresolved);
  const firstGap = open[0];
  const followup = firstGap ? await host.agent({
    input: `Resolve this exact gap once from /opt/skillscript sources, or return it unchanged: ${JSON.stringify({ gap: firstGap })} Return {complete, evidence, unresolved}.`,
    schema: evidenceSchema, label: "gap-followup"
  }) : null;
  const followupC = firstGap ? compact(followup, "followup") : null;
  const all = followupC ? [...compacts, followupC] : compacts;
  const unresolved = followupC ? [...open.slice(1), ...followupC.unresolved] : open;
  const evidence = all.flatMap((c) => c.evidence.map((v) => ({ source: c.scope, ref: c.ref, value: v })));
  const refs = [...new Set(all.map((c) => c.ref).filter(Boolean))];
  const notes = all.flatMap((c) => c.notes);
  const synthesis = await host.agent({
    input: `Synthesize a port plan from this compact evidence (do NOT write the full port; produce a precise build checklist): ${JSON.stringify({ evidence, refs, unresolved, notes })} Identify: parser module layout, lint rule execution order, JS-emulation helpers required (utf16, jsonStringify, jsonParse errors, localeCompare, regex shims), CLI report construction, and test strategy. Return {complete, evidence, unresolved}.`,
    schema: evidenceSchema, label: "synthesis"
  });
  const synthData = synthesis && !synthesis.error_kind && synthesis.data ? synthesis.data : null;
  const report = {
    status: "complete",
    unresolved,
    synthesis: { ref: synthesis?.ref ?? null, data: synthData, text: synthesis?.text ?? null,
      notes: notesFor(synthesis, "synthesis"), error_kind: synthesis?.error_kind ?? null },
    evidence, notes,
    refs
  };
  return report;
}