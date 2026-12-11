// upstream/src/skillcheck-ref.ts
import { readFileSync } from "node:fs";

// upstream/src/parser.ts
var RUNTIME_INTRINSIC_FN_NAMES = [
  "emit",
  // output to skill consumer
  "inline",
  // compile-time skill composition
  "execute_skill",
  // runtime skill invocation (dispatches via $ execute_skill)
  "shell",
  // local subprocess
  "file_read",
  // read file contents at runtime
  "file_write",
  // write file contents at runtime
  "notify"
  // mid-skill synchronous agent alert via AgentConnector(s)
];
function normalizeEnumValue(raw, allowed) {
  const lower = raw.toLowerCase();
  for (const candidate of allowed) {
    if (candidate.toLowerCase() === lower) return candidate;
  }
  return null;
}
var REQUIRES_LINE = /^(user-var|system-var):([A-Za-z0-9_-]+)\s*(?:→|->)\s*([A-Za-z_][\w-]*)\s*(?:\(\s*fallback\s*:\s*(.+?)\s*\)\s*)?$/;
var CAPABILITY_TOKEN = /^[a-z_][a-z0-9_]*\.[a-z_][a-z0-9_]*$/;
var SECRET_REQUIRE_TOKEN = /^secret\.([A-Za-z_]\w*)$/;
var SET_OP_REGEX = /^\$set\s+([A-Za-z_]\w*)\s*=\s*([\s\S]*)$/;
var APPEND_OP_REGEX = /^\$append\s+([A-Za-z_]\w*)\s+([\s\S]+)$/;
var FOREACH_OP_REGEX = /^foreach\s+([A-Za-z_]\w*)\s+in\s+(.+?):\s*$/;
var IF_OP_REGEX = /^if\s+(.+?):\s*$/;
var ELIF_OP_REGEX = /^elif\s+(.+?):\s*$/;
var UNKNOWN_BLOCK_INTRODUCER_RE = /^[A-Za-z_][\w-]*(?:\s+.*)?:\s*$/;
function extractApprovedKwarg(body) {
  const m = /\bapproved\s*=\s*(?:"([^"]*)"|'([^']*)')/.exec(body);
  if (m === null) return void 0;
  return m[1] ?? m[2] ?? "";
}
var NO_SPACE_DISPATCH_RE = /^\$(?!set\b|append\b)\w+\s/;
var MCP_CONNECTOR_PREFIX = /^([a-z_][a-z0-9_-]*)\.(?=[A-Za-z_])([\s\S]*)$/;
var REF_PATTERN = '\\$(?:\\([A-Za-z_]\\w*(?:\\.[A-Za-z_]\\w*)*(?:\\s*\\|\\s*[A-Za-z_]\\w*(?:\\s*:\\s*"[^"]*")?)*\\)|\\{[A-Za-z_]\\w*(?:\\.[A-Za-z_]\\w*)*(?:\\s*\\|\\s*[A-Za-z_]\\w*(?:\\s*:\\s*"[^"]*")?)*\\})';
var REF_PATTERN_NO_FILTER = "\\$(?:\\([A-Za-z_]\\w*(?:\\.[A-Za-z_]\\w*)*\\)|\\{[A-Za-z_]\\w*(?:\\.[A-Za-z_]\\w*)*\\})";
var COND_TRUTHY = new RegExp(`^\\s*${REF_PATTERN}\\s*$`);
var COND_EQ = new RegExp(`^\\s*${REF_PATTERN}\\s*(?:==|!=)\\s*"[^"]*"\\s*$`);
var COND_EQ_REF = new RegExp(`^\\s*${REF_PATTERN}\\s*(?:==|!=)\\s*${REF_PATTERN}\\s*$`);
var COND_CMP = new RegExp(`^\\s*${REF_PATTERN}\\s*(?:<=|>=|<|>)\\s*"[^"]*"\\s*$`);
var COND_CMP_REF = new RegExp(`^\\s*${REF_PATTERN}\\s*(?:<=|>=|<|>)\\s*${REF_PATTERN}\\s*$`);
var COND_IN = new RegExp(`^\\s*${REF_PATTERN}\\s+(?:not\\s+)?in\\s+${REF_PATTERN_NO_FILTER}\\s*$`);
var MAX_CONDITION_LENGTH = 4096;
var MAX_CONDITION_DEPTH = 64;
function validateCondition(cond) {
  const trimmed = cond.trim();
  if (trimmed.length > MAX_CONDITION_LENGTH) return false;
  return validateCompoundCondition(trimmed, 0);
}
function validateCompoundCondition(cond, depth) {
  if (depth > MAX_CONDITION_DEPTH) return false;
  const stripped = stripOuterCondParens(cond);
  const orIdx = findOuterCondToken(stripped, "or");
  if (orIdx >= 0) {
    return validateCompoundCondition(stripped.slice(0, orIdx).trim(), depth + 1) && validateCompoundCondition(stripped.slice(orIdx + 4).trim(), depth + 1);
  }
  const andIdx = findOuterCondToken(stripped, "and");
  if (andIdx >= 0) {
    return validateCompoundCondition(stripped.slice(0, andIdx).trim(), depth + 1) && validateCompoundCondition(stripped.slice(andIdx + 5).trim(), depth + 1);
  }
  const lead = stripped.trimStart();
  if (lead.startsWith("not ")) return validateCompoundCondition(lead.slice(4), depth + 1);
  return COND_TRUTHY.test(stripped) || COND_EQ.test(stripped) || COND_EQ_REF.test(stripped) || COND_CMP.test(stripped) || COND_CMP_REF.test(stripped) || COND_IN.test(stripped);
}
function findOuterCondToken(cond, token) {
  let depth = 0;
  let inQuote = null;
  let bestIdx = -1;
  for (let i = 0; i < cond.length; i++) {
    const ch = cond[i];
    if (inQuote !== null) {
      if (ch === inQuote) inQuote = null;
      continue;
    }
    if (ch === '"' || ch === "'") {
      inQuote = ch;
      continue;
    }
    if (ch === "(") {
      depth++;
      continue;
    }
    if (ch === ")") {
      depth = Math.max(0, depth - 1);
      continue;
    }
    if (depth !== 0) continue;
    if (ch === " " && cond.slice(i + 1, i + 1 + token.length) === token) {
      const after = cond[i + 1 + token.length];
      if (after === " " || after === "	") bestIdx = i;
    }
  }
  return bestIdx;
}
function stripOuterCondParens(cond) {
  const trimmed = cond.trim();
  if (!trimmed.startsWith("(") || !trimmed.endsWith(")")) return trimmed;
  let depth = 0;
  let inQuote = null;
  for (let i = 0; i < trimmed.length - 1; i++) {
    const ch = trimmed[i];
    if (inQuote !== null) {
      if (ch === inQuote) inQuote = null;
      continue;
    }
    if (ch === '"' || ch === "'") {
      inQuote = ch;
      continue;
    }
    if (ch === "(") depth++;
    else if (ch === ")") {
      depth--;
      if (depth === 0) return trimmed;
    }
  }
  return trimmed.slice(1, -1).trim();
}
var SINGLE_EQ_IN_COND = /\$(?:\([^)]+\)|\{[^}]+\})\s*=(?!=)\s*"[^"]*"/;
function detectSingleEqualsInCondition(cond) {
  const m = SINGLE_EQ_IN_COND.exec(cond);
  if (m === null) return null;
  const fixed = cond.replace(/\$\(([^)]+)\)\s*=(?!=)\s*"([^"]*)"/, '$($1) == "$2"').replace(/\$\{([^}]+)\}\s*=(?!=)\s*"([^"]*)"/, '${$1} == "$2"');
  return `\`=\` is not valid in a condition; use \`==\` for equality. rewrite as: \`${fixed}\``;
}
var RESERVED_KEYWORDS_CURRENT = /* @__PURE__ */ new Set([
  "default",
  "needs",
  "if",
  "elif",
  "else",
  "foreach",
  "in",
  "not",
  "unsafe"
]);
var RESERVED_KEYWORDS_FUTURE = /* @__PURE__ */ new Set([
  "while",
  "for",
  "match",
  "try",
  "catch",
  "return"
]);
var ALL_RESERVED = /* @__PURE__ */ new Set([...RESERVED_KEYWORDS_CURRENT, ...RESERVED_KEYWORDS_FUTURE]);
function checkReserved(name, positionLabel, suggestionExample) {
  if (!ALL_RESERVED.has(name)) return null;
  const futureNote = RESERVED_KEYWORDS_FUTURE.has(name) ? " (future-reserved for v2 grammar)" : "";
  return `'${name}' is a reserved keyword${futureNote} and cannot be used as ${positionLabel}. Rename (e.g., ${suggestionExample}).`;
}
var INDENT_STEP = 4;
function leadingSpaces(rawLine) {
  const m = /^( *)/.exec(rawLine);
  return m ? m[1].length : 0;
}
function nextNonBlankLineIsIndented(lines, fromIdx) {
  for (let j = fromIdx + 1; j < lines.length; j++) {
    const next = lines[j].replace(/\s+$/, "");
    if (next === "") continue;
    return /^\s/.test(next);
  }
  return false;
}
function findTabIndentedLines(source) {
  const offenders = [];
  const lines = source.split("\n");
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    const match = /^[\t ]*/.exec(line);
    if (match !== null && match[0].includes("	")) {
      offenders.push(i + 1);
    }
  }
  return offenders;
}
var RESERVED_ENVELOPE_FIELDS = /* @__PURE__ */ new Set([
  "skill_name",
  "outputs",
  "transcript",
  "errors",
  "target_order",
  "fallbacks",
  "agent_delivery_receipts",
  "final_vars"
]);
function stripMatchedQuotes(s) {
  if (s.length < 2) return s;
  const first = s[0];
  const last = s[s.length - 1];
  if ((first === '"' || first === "'") && first === last) {
    return s.slice(1, -1);
  }
  return s;
}
function splitVarsLine(value) {
  const parts = [];
  let cur = "", depth = 0;
  let q = null;
  for (let i = 0; i < value.length; i++) {
    const ch = value[i];
    if (q) {
      cur += ch;
      if (ch === q) q = null;
      continue;
    }
    if (ch === '"' || ch === "'") {
      cur += ch;
      q = ch;
      continue;
    }
    if (ch === "[" || ch === "{") {
      depth++;
      cur += ch;
      continue;
    }
    if (ch === "]" || ch === "}") {
      depth = Math.max(0, depth - 1);
      cur += ch;
      continue;
    }
    if (ch === "," && depth === 0) {
      const rest = value.slice(i + 1);
      const m = rest.match(/^\s*[A-Za-z_][\w-]*\s*([=,:]|$)/);
      if (m !== null && (!cur.includes("=") || m[1] === "=" || m[1] === ":")) {
        if (m[1] === ":") {
          const tail = rest.slice(m[0].length);
          if (tail.startsWith("//")) {
            cur += ch;
            continue;
          }
        }
        parts.push(cur);
        cur = "";
        continue;
      }
    }
    cur += ch;
  }
  parts.push(cur);
  return parts;
}
function foldQuotedContinuations(lines) {
  const out = [];
  let buffer = null;
  let inTripleAccum = false;
  for (const line of lines) {
    if (buffer === null) {
      if (hasUnclosedTriple(line)) {
        buffer = line;
        inTripleAccum = true;
      } else if (isKwargBearingLine(line) && hasUnclosedQuote(line)) {
        buffer = line;
        inTripleAccum = false;
      } else {
        out.push(line);
      }
    } else {
      buffer = buffer + "\n" + line;
      const closed = inTripleAccum ? !hasUnclosedTriple(buffer) : !hasUnclosedQuote(buffer);
      if (closed) {
        out.push(buffer);
        buffer = null;
        inTripleAccum = false;
      }
    }
  }
  if (buffer !== null) out.push(buffer);
  return out;
}
function isKwargBearingLine(line) {
  const stripped = line.replace(/^\s+/, "");
  return stripped.startsWith("~ ") || stripped.startsWith("> ") || stripped.startsWith("& ");
}
function hasUnclosedQuote(text) {
  let inDouble = false;
  let inSingle = false;
  for (const ch of text) {
    if (!inSingle && ch === '"') inDouble = !inDouble;
    else if (!inDouble && ch === "'") inSingle = !inSingle;
  }
  return inDouble || inSingle;
}
function hasUnclosedTriple(text) {
  let count = 0;
  for (let i = 0; i <= text.length - 3; ) {
    if (text[i] === '"' && text[i + 1] === '"' && text[i + 2] === '"') {
      count++;
      i += 3;
    } else {
      i++;
    }
  }
  return count % 2 === 1;
}
function splitTriggersLine(value) {
  const sourcePattern = ["cron", "event"].join("|");
  const splitRegex = new RegExp(`,\\s*(?=(?:${sourcePattern})\\s*:)`, "g");
  return value.split(splitRegex);
}
function processSetValue(raw) {
  const trimmed = raw.replace(/\s+$/, "");
  if (trimmed.length >= 6 && trimmed.startsWith('"""') && trimmed.endsWith('"""')) {
    return dedentTripleQuoteBody(interpretDoubleQuotedEscapes(trimmed.slice(3, -3)));
  }
  if (trimmed.length >= 2) {
    const first = trimmed[0];
    const last = trimmed[trimmed.length - 1];
    if (first === '"' && last === '"') {
      return interpretDoubleQuotedEscapes(trimmed.slice(1, -1));
    }
    if (first === "'" && last === "'") {
      return trimmed.slice(1, -1);
    }
  }
  return trimmed;
}
function dedentTripleQuoteBody(body) {
  const lines = body.split("\n");
  if (lines.length === 1) return body;
  if (lines.length > 0 && lines[0].trim() === "") lines.shift();
  if (lines.length > 0 && lines[lines.length - 1].trim() === "") lines.pop();
  let commonIndent = null;
  for (const line of lines) {
    if (line.trim() === "") continue;
    const m = /^[ \t]*/.exec(line);
    const indent = m !== null ? m[0] : "";
    if (commonIndent === null) {
      commonIndent = indent;
      continue;
    }
    let i = 0;
    while (i < commonIndent.length && i < indent.length && commonIndent[i] === indent[i]) i++;
    commonIndent = commonIndent.slice(0, i);
    if (commonIndent === "") break;
  }
  if (commonIndent === null || commonIndent.length === 0) {
    return lines.join("\n");
  }
  return lines.map((line) => line.startsWith(commonIndent) ? line.slice(commonIndent.length) : line).join("\n");
}
function interpretDoubleQuotedEscapes(s) {
  return s.replace(/\\(["\\nt])/g, (match, ch) => {
    switch (ch) {
      case '"':
        return '"';
      case "\\":
        return "\\";
      case "n":
        return "\n";
      case "t":
        return "	";
      default:
        return match;
    }
  });
}
function tokenizeKeywordArgs(input) {
  const tokens = [];
  let current = "";
  let inQuote = null;
  let inTriple = false;
  let bracketDepth = 0;
  for (let i = 0; i < input.length; i++) {
    const ch = input[i];
    if (inTriple) {
      current += ch;
      if (ch === '"' && input[i + 1] === '"' && input[i + 2] === '"') {
        current += input[i + 1];
        current += input[i + 2];
        i += 2;
        inTriple = false;
      }
      continue;
    }
    if (inQuote) {
      current += ch;
      if (ch === "\\" && i + 1 < input.length) {
        const next = input[i + 1];
        if (next === inQuote || next === "\\") {
          current += next;
          i++;
          continue;
        }
      }
      if (ch === inQuote) inQuote = null;
      continue;
    }
    if (ch === '"' && input[i + 1] === '"' && input[i + 2] === '"') {
      current += '"""';
      i += 2;
      inTriple = true;
      continue;
    }
    if (ch === '"' || ch === "'") {
      current += ch;
      inQuote = ch;
      continue;
    }
    if (ch === "[" || ch === "{") {
      bracketDepth++;
      current += ch;
      continue;
    }
    if (ch === "]" || ch === "}") {
      bracketDepth = Math.max(0, bracketDepth - 1);
      current += ch;
      continue;
    }
    if (/\s/.test(ch) && bracketDepth === 0) {
      if (current.trim() !== "") tokens.push(current);
      current = "";
      continue;
    }
    current += ch;
  }
  if (current.trim() !== "") tokens.push(current);
  return tokens;
}
function extractParenBody(text, openIdx) {
  if (text[openIdx] !== "(") return null;
  let depth = 1;
  let inQuote = null;
  let inTriple = false;
  for (let i = openIdx + 1; i < text.length; i++) {
    const ch = text[i];
    if (inTriple) {
      if (ch === '"' && text[i + 1] === '"' && text[i + 2] === '"') {
        i += 2;
        inTriple = false;
      }
      continue;
    }
    if (inQuote !== null) {
      if (ch === "\\" && i + 1 < text.length) {
        const next = text[i + 1];
        if (next === inQuote || next === "\\") {
          i++;
          continue;
        }
      }
      if (ch === inQuote) inQuote = null;
      continue;
    }
    if (ch === '"' && text[i + 1] === '"' && text[i + 2] === '"') {
      i += 2;
      inTriple = true;
      continue;
    }
    if (ch === '"' || ch === "'") {
      inQuote = ch;
      continue;
    }
    if (ch === "(") depth++;
    else if (ch === ")") {
      depth--;
      if (depth === 0) return { body: text.slice(openIdx + 1, i), endIdx: i };
    }
  }
  return null;
}
function splitTopLevelCommas(text) {
  const parts = [];
  let cur = "";
  let depth = 0;
  let inQuote = null;
  let inTriple = false;
  for (let i = 0; i < text.length; i++) {
    const ch = text[i];
    if (inTriple) {
      cur += ch;
      if (ch === '"' && text[i + 1] === '"' && text[i + 2] === '"') {
        cur += text[i + 1];
        cur += text[i + 2];
        i += 2;
        inTriple = false;
      }
      continue;
    }
    if (inQuote !== null) {
      cur += ch;
      if (ch === inQuote) inQuote = null;
      continue;
    }
    if (ch === '"' && text[i + 1] === '"' && text[i + 2] === '"') {
      cur += '"""';
      i += 2;
      inTriple = true;
      continue;
    }
    if (ch === '"' || ch === "'") {
      cur += ch;
      inQuote = ch;
      continue;
    }
    if (ch === "(" || ch === "[" || ch === "{") {
      depth++;
      cur += ch;
      continue;
    }
    if (ch === ")" || ch === "]" || ch === "}") {
      depth = Math.max(0, depth - 1);
      cur += ch;
      continue;
    }
    if (ch === "," && depth === 0) {
      const t2 = cur.trim();
      if (t2 !== "") parts.push(t2);
      cur = "";
      continue;
    }
    cur += ch;
  }
  const t = cur.trim();
  if (t !== "") parts.push(t);
  return parts;
}
var FN_CALL_PREFIX = /^([a-z_][\w]*)\s*\(/;
function splitMcpConnectorPrefix(body) {
  const m = MCP_CONNECTOR_PREFIX.exec(body);
  if (m === null) return { connector: void 0, rest: body };
  return { connector: m[1], rest: m[2] };
}
function popToDepth(stack, targetDepth) {
  while (stack.length > 0 && stack[stack.length - 1].depth > targetDepth) {
    stack.pop();
  }
}
function extractSkillFromMarkdown(source) {
  const re = /^```(?:skillscript|skill)\s*\n([\s\S]*?)^```\s*$/m;
  const match = re.exec(source);
  if (match === null) return null;
  return match[1];
}
function parse(source) {
  const extracted = extractSkillFromMarkdown(source);
  const effectiveSource = extracted !== null ? extracted : source;
  const lines = foldQuotedContinuations(effectiveSource.split("\n"));
  const result = {
    name: null,
    description: null,
    tags: [],
    type: "procedural",
    status: null,
    approvalToken: null,
    timeout: null,
    deadline: null,
    vars: [],
    returns: [],
    requires: [],
    secretRequires: [],
    requiredCapabilities: [],
    targets: /* @__PURE__ */ new Map(),
    entryTarget: null,
    entryTargetExplicit: false,
    triggers: [],
    outputs: [],
    outputTemplate: null,
    templateAmbiguousLines: [],
    eventType: null,
    templates: [],
    autonomous: null,
    parseErrors: []
  };
  const tabLines = findTabIndentedLines(source);
  if (tabLines.length > 0) {
    const shown = tabLines.slice(0, 3).join(", ");
    const more = tabLines.length > 3 ? ` (+${tabLines.length - 3} more)` : "";
    result.parseErrors.push(
      `Tab characters in indentation at line ${shown}${more}. Skillscript requires spaces-only indentation \u2014 replace tabs with spaces (conventional indent is 4 spaces).`
    );
  }
  let currentTarget = null;
  let scopeStack = [];
  const templateLines = [];
  let hasTargetOrDefaultBeenSeen = false;
  let templateContentBeforeTarget = false;
  let templateContentAfterTarget = false;
  const recordTemplate = (rawLine, line) => {
    templateLines.push(rawLine);
    const isNonBlank = line !== "";
    if (isNonBlank) {
      if (hasTargetOrDefaultBeenSeen) templateContentAfterTarget = true;
      else templateContentBeforeTarget = true;
    }
  };
  for (let i = 0; i < lines.length; i++) {
    const rawLine = lines[i];
    const line = rawLine.replace(/\s+$/, "");
    if (line === "") {
      if (currentTarget === null) {
        recordTemplate(rawLine, line);
      }
      continue;
    }
    if (!line.startsWith("#")) {
      if (!/^\s/.test(line)) {
        if (/^(if|elif)\s+/.test(line) || /^else:\s*$/.test(line)) {
        } else {
          const identColon = /^([A-Za-z_][\w-]*)\s*:(.*)$/.exec(line);
          if (identColon !== null) {
            const isDefault = identColon[1] === "default";
            const hasOpBlock = nextNonBlankLineIsIndented(lines, i);
            const afterColon = identColon[2].trim();
            if (isDefault || hasOpBlock) {
              hasTargetOrDefaultBeenSeen = true;
            } else {
              if (afterColon === "") {
                result.templateAmbiguousLines.push(i + 1);
              }
              recordTemplate(rawLine, line);
              continue;
            }
          } else {
            recordTemplate(rawLine, line);
            continue;
          }
        }
      } else {
        if (!hasTargetOrDefaultBeenSeen && (currentTarget === null || scopeStack.length === 0)) {
          recordTemplate(rawLine, line);
          continue;
        }
      }
    }
    if (line === "") {
      continue;
    }
    if (line.startsWith("#")) {
      const stripped2 = line.replace(/^#\s*/, "");
      const colonIdx = stripped2.indexOf(":");
      if (colonIdx === -1) continue;
      const key = stripped2.slice(0, colonIdx).trim().toLowerCase();
      const value = stripped2.slice(colonIdx + 1).trim();
      if (key === "skill") {
        const diag = checkReserved(value, "a skill name", `${value}-task`);
        if (diag !== null) result.parseErrors.push(diag);
        result.name = value;
      } else if (key === "description") {
        result.description = value;
      } else if (key === "type") {
        const norm = normalizeEnumValue(value, ["procedural", "data"]);
        if (norm !== null) {
          result.type = norm;
        } else {
          result.parseErrors.push(`\`# Type:\` value must be 'procedural' or 'data' (got '${value}')`);
        }
      } else if (key === "status") {
        const parts = value.split(/\s+/);
        const statusRaw = parts[0] ?? "";
        const tokenRaw = parts.slice(1).join(" ").trim();
        const norm = normalizeEnumValue(statusRaw, ["Draft", "Approved", "Disabled"]);
        if (norm !== null) {
          result.status = norm;
          if (tokenRaw.length > 0) {
            if (norm !== "Approved") {
              result.parseErrors.push(`\`# Status:\` only 'Approved' may carry an approval token (got status '${norm}' with token '${tokenRaw}')`);
            } else {
              result.approvalToken = tokenRaw;
            }
          }
        } else {
          result.parseErrors.push(`\`# Status:\` value must be 'Draft', 'Approved', or 'Disabled' (got '${statusRaw}')`);
        }
      } else if (key === "autonomous") {
        const lower = value.toLowerCase();
        if (lower === "true") result.autonomous = true;
        else if (lower === "false") result.autonomous = false;
        else result.parseErrors.push(`\`# Autonomous:\` value must be 'true' or 'false' (got '${value}')`);
      } else if (key === "timeout") {
        if (/\$[(\{]/.test(value)) {
          result.timeout = value;
        } else {
          const n = parseInt(value, 10);
          if (!Number.isFinite(n) || n <= 0) {
            result.parseErrors.push(`\`# Timeout:\` must be a positive integer (seconds) or a \`$(VAR)\` ref (got '${value}').`);
          } else {
            result.timeout = n;
          }
        }
      } else if (key === "deadline") {
        if (/\$[(\{]/.test(value)) {
          result.deadline = value;
        } else {
          const n = parseInt(value, 10);
          if (!Number.isFinite(n) || n <= 0) {
            result.parseErrors.push(`\`# Deadline:\` must be a positive integer (seconds) or a \`$(VAR)\` ref (got '${value}').`);
          } else {
            result.deadline = n;
          }
        }
      } else if (key === "vars") {
        if (value.toLowerCase() === "(none)" || value === "") {
          result.vars = [];
        } else {
          result.vars = splitVarsLine(value).map((entry) => {
            const trimmed = entry.trim();
            const eq = trimmed.indexOf("=");
            const varName = eq === -1 ? trimmed : trimmed.slice(0, eq).trim();
            const diag = checkReserved(varName, "a variable name", `${varName}_value`);
            if (diag !== null) result.parseErrors.push(diag);
            if (eq === -1) {
              return { name: varName, required: true };
            }
            return {
              name: varName,
              default: stripMatchedQuotes(trimmed.slice(eq + 1).trim()),
              required: false
            };
          });
        }
      } else if (key === "returns") {
        if (value.toLowerCase() === "(none)" || value === "") {
          result.returns = [];
        } else {
          const names = [];
          for (const entry of value.split(",")) {
            const trimmed = entry.trim();
            if (trimmed === "") continue;
            const eq = trimmed.indexOf("=");
            if (eq !== -1) {
              result.parseErrors.push(
                `\`# Returns: ${trimmed}\` \u2014 \`# Returns:\` declares export names only; no defaults. Did you mean \`# Vars: ${trimmed}\` (input default) or \`# Returns: ${trimmed.slice(0, eq).trim()}\` (export declaration)?`
              );
              continue;
            }
            const diag = checkReserved(trimmed, "a return name", `${trimmed}_value`);
            if (diag !== null) result.parseErrors.push(diag);
            if (RESERVED_ENVELOPE_FIELDS.has(trimmed)) {
              result.parseErrors.push(
                `\`# Returns: ${trimmed}\` \u2014 '${trimmed}' collides with a reserved result-envelope field (one of: ${Array.from(RESERVED_ENVELOPE_FIELDS).sort().join(", ")}). The caller's bound \`-> R\` always exposes these structural fields; declaring a return with the same name would silently shadow them. Rename the variable.`
              );
              continue;
            }
            names.push(trimmed);
          }
          result.returns = names;
        }
      } else if (key === "onerror") {
        result.parseErrors.push(
          '`# OnError:` is no longer a supported header \u2014 it was never wired to runtime error handling, so a skill relying on it had no recovery at all. Remove it and use a target-level `else:` block for recovery logic, or an op-level `(fallback: "...")` trailer to degrade a single op.'
        );
      } else if (key === "tags") {
        if (value.toLowerCase() !== "(none)" && value !== "") {
          for (const entry of value.split(",")) {
            const t = entry.trim().toLowerCase();
            if (t !== "" && !result.tags.includes(t)) result.tags.push(t);
          }
        }
      } else if (key === "triggers") {
        if (value.toLowerCase() === "(none)" || value === "") continue;
        for (const raw of splitTriggersLine(value)) {
          const decl = raw.trim();
          if (decl === "") continue;
          const colon = decl.indexOf(":");
          if (colon === -1) {
            result.parseErrors.push(`Malformed \`# Triggers:\` declaration '${decl}' \u2014 expected '<source>: <name>'`);
            continue;
          }
          const rawSource = decl.slice(0, colon).trim();
          const name = decl.slice(colon + 1).trim();
          const allowed = ["cron", "event"];
          const source2 = normalizeEnumValue(rawSource, allowed);
          if (source2 === null) {
            result.parseErrors.push(`Unsupported trigger source '${rawSource}' \u2014 allowed: ${allowed.join(", ")}`);
            continue;
          }
          if (name === "") {
            result.parseErrors.push(`\`# Triggers:\` declaration '${decl}' has empty name`);
            continue;
          }
          result.triggers.push({ source: source2, name });
        }
      } else if (key === "output") {
        if (value.toLowerCase() === "(none)" || value === "") continue;
        for (const raw of splitVarsLine(value)) {
          const decl = raw.trim();
          if (decl === "") continue;
          const allowedKinds = ["text", "agent", "template", "file", "none"];
          const colon = decl.indexOf(":");
          if (colon === -1) {
            const bareKind = normalizeEnumValue(decl, allowedKinds);
            if (bareKind === "text" || bareKind === "none") {
              result.outputs.push({ kind: bareKind });
            } else {
              result.parseErrors.push(`\`# Output:\` kind '${decl}' missing target \u2014 kinds 'agent', 'template', 'file' require '<kind>: <target>'. Only 'text' and 'none' are bare-only.`);
            }
            continue;
          }
          const rawKind = decl.slice(0, colon).trim();
          const target = decl.slice(colon + 1).trim();
          const kind2 = normalizeEnumValue(rawKind, allowedKinds);
          if (kind2 === null) {
            result.parseErrors.push(`Unsupported output kind '${rawKind}' \u2014 allowed: ${allowedKinds.join(", ")}`);
            continue;
          }
          if (kind2 === "text" || kind2 === "none") {
            result.parseErrors.push(`\`# Output:\` kind '${kind2}' is bare-only \u2014 no target accepted (got '${target}'). Use '# Output: ${kind2}' instead.`);
            continue;
          }
          if (target === "") {
            result.parseErrors.push(`\`# Output:\` kind '${kind2}' requires a target after the colon`);
            continue;
          }
          result.outputs.push({ kind: kind2, target });
        }
      } else if (key === "event-type") {
        result.eventType = value === "" ? null : value;
      } else if (key === "templates") {
        if (value.toLowerCase() === "(none)" || value === "") {
          result.templates = [];
        } else {
          result.templates = splitVarsLine(value).map((s) => s.trim()).filter((s) => s !== "");
        }
      } else if (key === "requires") {
        if (value.toLowerCase() === "(none)" || value === "") continue;
        const match = REQUIRES_LINE.exec(value);
        if (match) {
          const [, namespace, k, target, fallback] = match;
          result.requires.push({
            namespace,
            key: k,
            target,
            // v0.2.12 Bug 22: strip surrounding quotes on the fallback —
            // every other (fallback: "...") parse site routes through
            // processSetValue. Pre-fix, `(fallback: "stranger")` bound the
            // target var to the literal string `"stranger"` (quotes and all).
            fallback: fallback === void 0 ? null : processSetValue(fallback),
            raw: value
          });
        } else {
          const tokens = value.trim().split(/\s+/);
          if (tokens.length > 0 && tokens.every((t) => SECRET_REQUIRE_TOKEN.test(t) || CAPABILITY_TOKEN.test(t))) {
            for (const t of tokens) {
              const secretMatch = SECRET_REQUIRE_TOKEN.exec(t);
              if (secretMatch) result.secretRequires.push(secretMatch[1]);
              else result.requiredCapabilities.push(t);
            }
          }
        }
      }
      continue;
    }
    if (!/^\s/.test(line) && /^(if|elif)\s+/.test(line)) {
      result.parseErrors.push("`if:` / `elif:` only valid inside a target body, not at top level");
      continue;
    }
    if (!/^\s/.test(line) && /^else:\s*$/.test(line)) {
      if (!currentTarget || scopeStack.length === 0) {
        result.parseErrors.push("`else:` block has no preceding target body to attach to");
        continue;
      }
      const top = scopeStack[scopeStack.length - 1];
      if (top.kind === "target-else") {
        result.parseErrors.push(`Nested or duplicate \`else:\` block in target '${currentTarget.name}'`);
        continue;
      }
      scopeStack.pop();
      currentTarget.elseBlock = [];
      scopeStack.push({
        kind: "target-else",
        target: currentTarget,
        opsBucket: currentTarget.elseBlock,
        depth: INDENT_STEP
      });
      continue;
    }
    if (!/^\s/.test(line)) {
      const colonIdx = line.indexOf(":");
      if (colonIdx === -1) continue;
      const name = line.slice(0, colonIdx).trim();
      if (!/^[A-Za-z_][\w-]*$/.test(name)) continue;
      let depsStr = line.slice(colonIdx + 1).trim();
      if (/^needs\s*:\s*/.test(depsStr)) {
        depsStr = depsStr.replace(/^needs\s*:\s*/, "");
      }
      const deps = depsStr === "" ? [] : depsStr.split(/[\s,]+/).filter((s) => s !== "");
      if (name === "default") {
        result.entryTarget = deps[0] ?? null;
        result.entryTargetExplicit = true;
        currentTarget = null;
        scopeStack = [];
        continue;
      }
      const targetReserved = checkReserved(name, "a target name", `${name}_target`);
      if (targetReserved !== null) result.parseErrors.push(targetReserved);
      currentTarget = { name, deps, ops: [] };
      scopeStack = [{
        kind: "main",
        target: currentTarget,
        opsBucket: currentTarget.ops,
        depth: INDENT_STEP
      }];
      result.targets.set(name, currentTarget);
      continue;
    }
    if (!currentTarget || scopeStack.length === 0) {
      result.parseErrors.push(
        `Indented op '${line.replace(/^\s+/, "")}' has no enclosing target body. If this is a target's op, declare the target first (\`<name>:\` on its own line, then the indented ops below). If you meant to specify the entry point with ops inline, that's not supported \u2014 use \`<name>:\` + ops, then a separate \`default: <name>\` line.`
      );
      continue;
    }
    const lineIndent = leadingSpaces(rawLine);
    const stripped0 = line.replace(/^\s+/, "");
    let contIdx = -1;
    if (stripped0.startsWith("elif ") || /^else:\s*$/.test(stripped0)) {
      for (let i2 = scopeStack.length - 1; i2 >= 0; i2--) {
        const f = scopeStack[i2];
        if ((f.kind === "if" || f.kind === "elif") && f.depth === lineIndent + INDENT_STEP) {
          contIdx = i2;
          break;
        }
      }
    }
    if (contIdx >= 0) {
      const preTop = scopeStack[contIdx];
      const ifOp = preTop.ifOp;
      const continuationDepth = preTop.depth;
      scopeStack.length = contIdx;
      if (stripped0.startsWith("elif ")) {
        const elifMatch = ELIF_OP_REGEX.exec(stripped0);
        if (!elifMatch) {
          result.parseErrors.push(`Malformed \`elif\` op in target '${currentTarget.name}' \u2014 expected \`elif COND:\``);
          continue;
        }
        const cond = elifMatch[1].trim();
        const eqDiag = detectSingleEqualsInCondition(cond);
        if (eqDiag !== null) {
          result.parseErrors.push(`\`elif\` in target '${currentTarget.name}': ${eqDiag}`);
          const sinkBranch = { cond, body: [] };
          scopeStack.push({
            kind: "elif",
            target: currentTarget,
            opsBucket: sinkBranch.body,
            depth: continuationDepth,
            ifOp
          });
          continue;
        }
        if (!validateCondition(cond)) {
          result.parseErrors.push(`Unsupported condition in \`elif\` (target '${currentTarget.name}'): \`${cond}\` \u2014 supported shapes: truthy \`\${REF}\`; \`\${REF} ==/!=/</>/<=/>= "literal"\` or \`\${REF} ==/!=/</>/<=/>= \${REF}\`; \`\${REF} (not) in \${REF}\`; composable with \`and\` / \`or\` / \`not\` and parens. Filters + dotted-field allowed inside \`\${REF}\` (e.g. \`\${ITEMS|length} > "0"\`). To access fields on parsed JSON, use \`$ json_parse \${VAR} -> P\` then refer to \`\${P.field}\` (the \`\${VAR|filter}.field\` shape is not supported)`);
          const sinkBranch = { cond, body: [] };
          scopeStack.push({
            kind: "elif",
            target: currentTarget,
            opsBucket: sinkBranch.body,
            depth: continuationDepth,
            ifOp
          });
          continue;
        }
        const newBranch = { cond, body: [] };
        ifOp.ifBranches.push(newBranch);
        scopeStack.push({
          kind: "elif",
          target: currentTarget,
          opsBucket: newBranch.body,
          depth: continuationDepth,
          ifOp
        });
      } else {
        ifOp.ifElseBody = [];
        scopeStack.push({
          kind: "conditional-else",
          target: currentTarget,
          opsBucket: ifOp.ifElseBody,
          depth: continuationDepth,
          ifOp
        });
      }
      continue;
    }
    popToDepth(scopeStack, lineIndent);
    if (scopeStack.length === 0) continue;
    const topFrame = scopeStack[scopeStack.length - 1];
    if (topFrame.depth !== lineIndent) {
      result.parseErrors.push(
        `Mid-block indent change in target '${currentTarget.name}': line indented to ${lineIndent} spaces but enclosing block expects ${topFrame.depth}. Use consistent indentation within a block.`
      );
      continue;
    }
    const opBucket = topFrame.opsBucket;
    if (topFrame.kind === "main" && /^needs\s*:/.test(stripped0)) {
      const depsTail = stripped0.replace(/^needs\s*:\s*/, "");
      const newDeps = depsTail.split(/[\s,]+/).filter((s) => s !== "");
      for (const d of newDeps) currentTarget.deps.push(d);
      continue;
    }
    if (stripped0.startsWith("elif ")) {
      result.parseErrors.push(`\`elif\` without preceding \`if:\` in target '${currentTarget.name}'`);
      continue;
    }
    if (stripped0.startsWith("if ")) {
      const ifMatch = IF_OP_REGEX.exec(stripped0);
      if (!ifMatch) {
        result.parseErrors.push(`Malformed \`if\` op in target '${currentTarget.name}' \u2014 expected \`if COND:\``);
        continue;
      }
      const cond = ifMatch[1].trim();
      const eqDiag = detectSingleEqualsInCondition(cond);
      if (eqDiag !== null) {
        result.parseErrors.push(`\`if\` in target '${currentTarget.name}': ${eqDiag}`);
        const sinkBranch = { cond, body: [] };
        const sinkIfOp = { kind: "if", body: stripped0, ifBranches: [sinkBranch] };
        scopeStack.push({
          kind: "if",
          target: currentTarget,
          opsBucket: sinkBranch.body,
          depth: lineIndent + INDENT_STEP,
          ifOp: sinkIfOp
        });
        continue;
      }
      if (!validateCondition(cond)) {
        result.parseErrors.push(`Unsupported condition in \`if\` (target '${currentTarget.name}'): \`${cond}\` \u2014 supported shapes: truthy \`\${REF}\`; \`\${REF} ==/!=/</>/<=/>= "literal"\` or \`\${REF} ==/!=/</>/<=/>= \${REF}\`; \`\${REF} (not) in \${REF}\`; composable with \`and\` / \`or\` / \`not\` and parens. Filters + dotted-field allowed inside \`\${REF}\` (e.g. \`\${ITEMS|length} > "0"\`). To access fields on parsed JSON, use \`$ json_parse \${VAR} -> P\` then refer to \`\${P.field}\` (the \`\${VAR|filter}.field\` shape is not supported)`);
        const sinkBranch = { cond, body: [] };
        const sinkIfOp = { kind: "if", body: stripped0, ifBranches: [sinkBranch] };
        scopeStack.push({
          kind: "if",
          target: currentTarget,
          opsBucket: sinkBranch.body,
          depth: lineIndent + INDENT_STEP,
          ifOp: sinkIfOp
        });
        continue;
      }
      const firstBranch = { cond, body: [] };
      const ifOp = {
        kind: "if",
        body: stripped0,
        ifBranches: [firstBranch]
      };
      opBucket.push(ifOp);
      scopeStack.push({
        kind: "if",
        target: currentTarget,
        opsBucket: firstBranch.body,
        depth: lineIndent + INDENT_STEP,
        ifOp
      });
      continue;
    }
    if (stripped0.startsWith("> ")) {
      result.parseErrors.push(
        `Legacy \`>\` retrieval op in target '${currentTarget.name}' is no longer supported. Use \`$ data_read mode="fts|semantic|rerank" query="..." limit=N -> R\` (or qualify the connector: \`$ <connector>.data_read ...\`).`
      );
      continue;
    }
    if (stripped0.startsWith("~ ")) {
      result.parseErrors.push(
        `Legacy \`~\` LocalModel op in target '${currentTarget.name}' is no longer supported. Use \`$ llm prompt="..." [maxTokens=N] [model="..."] -> R\` (op-level \`timeout=N\` kwarg and trailing \`(fallback: "value")\` are honored).`
      );
      continue;
    }
    if (stripped0.startsWith("& ")) {
      result.parseErrors.push(
        `Legacy \`&\` inline op in target '${currentTarget.name}' is no longer supported. Use \`inline(skill="...")\` for compile-time data-skill inlines, or \`execute_skill(name="...", ...) -> R\` for runtime composition.`
      );
      continue;
    }
    if (stripped0.startsWith("foreach ")) {
      const fmatch = FOREACH_OP_REGEX.exec(stripped0);
      if (!fmatch) {
        result.parseErrors.push(`Malformed \`foreach\` op in target '${currentTarget.name}' \u2014 expected \`foreach IDENT in EXPR:\``);
        continue;
      }
      const [, iter, listExpr] = fmatch;
      const iterReserved = checkReserved(iter, "a foreach iterator", `${iter}_item`);
      if (iterReserved !== null) result.parseErrors.push(iterReserved);
      const foreachOp = {
        kind: "foreach",
        body: stripped0,
        foreachIter: iter,
        foreachList: listExpr.trim(),
        foreachBody: []
      };
      opBucket.push(foreachOp);
      scopeStack.push({
        kind: "foreach",
        target: currentTarget,
        opsBucket: foreachOp.foreachBody,
        depth: lineIndent + INDENT_STEP
      });
      continue;
    }
    {
      const fnPrefix = FN_CALL_PREFIX.exec(stripped0);
      if (fnPrefix !== null) {
        const fnName = fnPrefix[1];
        const parenOpenIdx = fnPrefix[0].length - 1;
        const parsed = extractParenBody(stripped0, parenOpenIdx);
        if (parsed === null) {
          result.parseErrors.push(
            `Malformed function-call op '${fnName}(...)' in target '${currentTarget.name}' \u2014 unbalanced parens.`
          );
          continue;
        }
        const kwArgs = {};
        let argErr = false;
        for (const arg of splitTopLevelCommas(parsed.body)) {
          const eq = arg.indexOf("=");
          if (eq === -1) {
            result.parseErrors.push(
              `Malformed function-call arg '${arg}' in '${fnName}(...)' (target '${currentTarget.name}') \u2014 expected name=value.`
            );
            argErr = true;
            continue;
          }
          const k = arg.slice(0, eq).trim();
          const v = arg.slice(eq + 1).trim();
          kwArgs[k] = processSetValue(v);
        }
        if (argErr) continue;
        const tail = stripped0.slice(parsed.endIdx + 1).trim();
        let outputVar;
        let fallback;
        if (tail !== "") {
          const tailMatch = /^(?:->\s*([A-Za-z_]\w*))?(?:\s*\(fallback\s*:\s*(.+?)\))?\s*$/.exec(tail);
          if (tailMatch !== null) {
            if (tailMatch[1] !== void 0) outputVar = tailMatch[1];
            if (tailMatch[2] !== void 0) fallback = processSetValue(tailMatch[2]);
          } else {
            result.parseErrors.push(
              `Malformed function-call op '${fnName}(...)' trailer in target '${currentTarget.name}': '${tail}' \u2014 expected '-> VAR' and/or '(fallback: "value")'.`
            );
            continue;
          }
        }
        const approved = kwArgs["approved"];
        if (fnName === "emit") {
          if (outputVar !== void 0) {
            result.parseErrors.push(
              `\`emit(...)\` in target '${currentTarget.name}' cannot bind a result with \`-> ${outputVar}\`. \`emit\` writes to the skill's emission stream; it has no return value. Drop the \`-> ${outputVar}\` binding, or use a binding-shaped op like \`ask(...) -> R\` / \`$ tool ... -> R\` if you intended to capture a value.`
            );
            continue;
          }
          const text = kwArgs["text"] ?? "";
          opBucket.push({
            kind: "emit",
            body: text,
            ...approved !== void 0 ? { approved } : {}
          });
          continue;
        }
        if (fnName === "inline") {
          const skill = kwArgs["skill"] ?? "";
          opBucket.push({
            kind: "inline",
            body: stripped0,
            ampParams: { skillName: skill, args: {} },
            ...outputVar !== void 0 ? { outputVar } : {},
            ...fallback !== void 0 ? { fallback } : {},
            ...approved !== void 0 ? { approved } : {}
          });
          continue;
        }
        if (fnName === "execute_skill") {
          const nameKwarg = kwArgs["name"];
          const skillNameKwarg = kwArgs["skill_name"];
          if (nameKwarg !== void 0 && skillNameKwarg !== void 0 && nameKwarg !== skillNameKwarg) {
            result.parseErrors.push(
              `\`execute_skill(...)\` in target '${currentTarget.name}': ambiguous kwargs \u2014 \`name\` and \`skill_name\` are aliases; supply only one (or matching values).`
            );
            continue;
          }
          const skillName = nameKwarg ?? skillNameKwarg ?? "";
          const rest = Object.entries(kwArgs).filter(([k]) => k !== "name" && k !== "skill_name" && k !== "approved");
          const inner = rest.map(([k, v]) => /\s/.test(v) || v.startsWith("{") || v.startsWith("[") ? `${k}=${v}` : `${k}="${v}"`).join(" ");
          opBucket.push({
            kind: "$",
            body: `execute_skill skill_name="${skillName}"${inner ? " " + inner : ""}`,
            ...outputVar !== void 0 ? { outputVar } : {},
            ...fallback !== void 0 ? { fallback } : {},
            ...approved !== void 0 ? { approved } : {}
          });
          continue;
        }
        if (fnName === "shell") {
          const command = kwArgs["command"];
          const unsafe = kwArgs["unsafe"] === "true";
          const argvRaw = kwArgs["argv"];
          if (argvRaw !== void 0 && command !== void 0) {
            result.parseErrors.push(
              `\`shell(...)\` in target '${currentTarget.name}': \`argv=[...]\` and \`command="..."\` are mutually exclusive. Pick one form: argv for explicit-token-list dispatch (safer; no shell), command for whitespace-tokenized OR (with unsafe=true) bash.`
            );
            continue;
          }
          if (argvRaw !== void 0 && unsafe) {
            result.parseErrors.push(
              `\`shell(...)\` in target '${currentTarget.name}': \`argv=[...]\` does not compose with \`unsafe=true\`. argv form skips the shell entirely (execv-class spawn) so there's no bash to opt into. Drop \`unsafe=true\` when using argv.`
            );
            continue;
          }
          if (argvRaw !== void 0) {
            let argv;
            try {
              const parsed2 = JSON.parse(argvRaw);
              if (!Array.isArray(parsed2) || !parsed2.every((e) => typeof e === "string")) {
                result.parseErrors.push(
                  `\`shell(argv=...)\` in target '${currentTarget.name}': argv must be a JSON array of strings. Got: ${argvRaw}.`
                );
                continue;
              }
              if (parsed2.length === 0) {
                result.parseErrors.push(
                  `\`shell(argv=[])\` in target '${currentTarget.name}': argv must have at least one element (the binary).`
                );
                continue;
              }
              argv = parsed2;
            } catch (err) {
              result.parseErrors.push(
                `\`shell(argv=...)\` in target '${currentTarget.name}': argv literal isn't valid JSON: ${err.message}. Shape: \`argv=["bin", "arg1", "arg2", ...]\` with each element JSON-quoted.`
              );
              continue;
            }
            opBucket.push({
              kind: "shell",
              body: "",
              argv,
              ...outputVar !== void 0 ? { outputVar } : {},
              ...fallback !== void 0 ? { fallback } : {},
              ...approved !== void 0 ? { approved } : {}
            });
            continue;
          }
          opBucket.push({
            kind: "shell",
            body: command ?? "",
            ...unsafe ? { policy: "unsafe" } : {},
            ...outputVar !== void 0 ? { outputVar } : {},
            ...fallback !== void 0 ? { fallback } : {},
            ...approved !== void 0 ? { approved } : {}
          });
          continue;
        }
        if (fnName === "file_read") {
          const path = kwArgs["path"] ?? "";
          const encoding = kwArgs["encoding"];
          opBucket.push({
            kind: "file_read",
            body: stripped0,
            fileParams: { path, ...encoding !== void 0 ? { encoding } : {} },
            ...outputVar !== void 0 ? { outputVar } : {},
            ...fallback !== void 0 ? { fallback } : {}
          });
          continue;
        }
        if (fnName === "file_write") {
          const path = kwArgs["path"] ?? "";
          const content = kwArgs["content"] ?? "";
          opBucket.push({
            kind: "file_write",
            body: stripped0,
            fileParams: { path, content },
            ...outputVar !== void 0 ? { outputVar } : {},
            ...approved !== void 0 ? { approved } : {}
          });
          continue;
        }
        if (fnName === "notify") {
          const agent = kwArgs["agent"] ?? "";
          const message = kwArgs["message"];
          const connectorsRaw = kwArgs["connectors"];
          const eventType = kwArgs["event_type"];
          const correlationId = kwArgs["correlation_id"];
          let connectors;
          if (connectorsRaw !== void 0) {
            try {
              const parsed2 = JSON.parse(connectorsRaw);
              if (Array.isArray(parsed2) && parsed2.every((c) => typeof c === "string")) {
                connectors = parsed2;
              } else {
                result.parseErrors.push(
                  `notify(connectors=...) in target '${currentTarget.name}' must be a JSON array of strings (got: ${connectorsRaw}).`
                );
              }
            } catch {
              result.parseErrors.push(
                `notify(connectors=...) in target '${currentTarget.name}' must be a JSON array literal (got: ${connectorsRaw}).`
              );
            }
          }
          opBucket.push({
            kind: "notify",
            body: stripped0,
            notifyParams: {
              agent,
              ...message !== void 0 ? { message } : {},
              ...connectors !== void 0 ? { connectors } : {},
              ...eventType !== void 0 ? { event_type: eventType } : {},
              ...correlationId !== void 0 ? { correlation_id: correlationId } : {}
            },
            ...outputVar !== void 0 ? { outputVar } : {},
            ...fallback !== void 0 ? { fallback } : {},
            ...approved !== void 0 ? { approved } : {}
          });
          continue;
        }
        result.parseErrors.push(
          `Unknown function-call op '${fnName}(...)' in target '${currentTarget.name}'. Runtime-intrinsic ops are: ${RUNTIME_INTRINSIC_FN_NAMES.join(", ")}. If this is an MCP tool, use \`$ ${fnName} args -> R\` shape instead.`
        );
        continue;
      }
    }
    const stripped = line.replace(/^\s+/, "");
    let kind = null;
    let body = "";
    let mcpConnectorForOp = void 0;
    if (stripped.startsWith("?? ") || stripped === "??") {
      result.parseErrors.push(
        `Legacy \`??\` ask op in target '${currentTarget.name}' is no longer supported. \`ask\` was removed in v0.16.0 \u2014 it conflated user-surfacing (which the runtime can't guarantee a channel for) with mutation-gating (already covered by \`approved="reason"\` per-op kwarg + \`# Autonomous: true\` skill flag). For input, use \`emit(text="...")\` and have the caller handle the round-trip. For mutation authorization, use \`approved=\` or \`# Autonomous:\`.`
      );
      continue;
    } else if (stripped.startsWith("$set ") || stripped === "$set") {
      const match = SET_OP_REGEX.exec(stripped);
      if (match) {
        const [, setName, rawValue] = match;
        opBucket.push({
          kind: "$set",
          body: stripped,
          setName,
          setValue: processSetValue(rawValue)
        });
      } else {
        const tail = stripped.slice(4).trim();
        let detail;
        if (tail === "") {
          detail = "missing variable name and `=` assignment. Canonical: `$set VAR = value`.";
        } else if (!tail.includes("=")) {
          detail = `'${tail.slice(0, 40)}' has no \`=\` assignment. Canonical: \`$set VAR = value\` (the \`=\` is required).`;
        } else if (/^\d/.test(tail)) {
          detail = `'${tail.slice(0, 40)}' starts with a digit. Variable names must start with a letter or underscore.`;
        } else if (/^[A-Za-z_]\w*\.[A-Za-z_]/.test(tail)) {
          detail = `'${tail.slice(0, 40)}' uses dotted target. \`$set\` binds top-level variables only; dotted writes aren't supported. Bind a parent var first via \`$set PARENT = {...}\` then mutate via \`$ json_parse\` + structured ops.`;
        } else {
          detail = `'${tail.slice(0, 40)}' doesn't match the \`VAR = value\` shape. Variable names: \`[A-Za-z_]\\w*\`. Canonical: \`$set VAR = value\`.`;
        }
        result.parseErrors.push(`Malformed \`$set\` op in target '${currentTarget.name}': ${detail}`);
      }
      continue;
    } else if (stripped.startsWith("$append ") || stripped === "$append") {
      const match = APPEND_OP_REGEX.exec(stripped);
      if (match) {
        const [, setName, rawValue] = match;
        if (/^=\s/.test(rawValue)) {
          result.parseErrors.push(
            `\`$append\` op in target '${currentTarget.name}' has \`= ...\` value shape. Did you mean \`$set ${setName} = ...\` (replace) or \`$append ${setName} <...>\` (append)? The canonical append syntax is \`$append VAR <value>\`.`
          );
          continue;
        }
        let unwrappedValue = rawValue;
        if (unwrappedValue.startsWith("<") && unwrappedValue.endsWith(">") && unwrappedValue.length >= 2) {
          unwrappedValue = unwrappedValue.slice(1, -1).trim();
        }
        opBucket.push({
          kind: "$append",
          body: stripped,
          setName,
          setValue: processSetValue(unwrappedValue)
        });
      } else {
        result.parseErrors.push(`Malformed \`$append\` op in target '${currentTarget.name}' \u2014 expected \`$append VAR <value>\` (value can be a literal, \`$(REF)\`, or filtered ref).`);
      }
      continue;
    } else if (stripped.startsWith("$ ") || stripped === "$") {
      const tail = stripped.slice(2).trim();
      const dollarOutMatch = /^(.+?)\s+->\s+([A-Za-z_]\w*)(?:\s+\(fallback\s*:\s*(.+?)\))?\s*$/.exec(tail);
      if (dollarOutMatch !== null) {
        const bodyPart = dollarOutMatch[1].trim();
        const { connector: connector2, rest: rest2 } = splitMcpConnectorPrefix(bodyPart);
        const dollarFallback = dollarOutMatch[3];
        const approvedKwarg = extractApprovedKwarg(rest2);
        opBucket.push({
          kind: "$",
          body: rest2,
          outputVar: dollarOutMatch[2],
          ...connector2 !== void 0 ? { mcpConnector: connector2 } : {},
          ...dollarFallback !== void 0 ? { fallback: processSetValue(dollarFallback) } : {},
          ...approvedKwarg !== void 0 ? { approved: approvedKwarg } : {}
        });
        continue;
      }
      const { connector, rest } = splitMcpConnectorPrefix(tail);
      kind = "$";
      body = rest;
      mcpConnectorForOp = connector;
    } else if (stripped.startsWith("? ") || stripped === "?") {
      kind = "?";
      body = stripped.slice(2).trim();
    } else if (stripped.startsWith("@ ") || stripped === "@") {
      result.parseErrors.push(
        `Legacy \`@\` shell op in target '${currentTarget.name}' is no longer supported. Use \`shell(command="...") [-> R] [(fallback: "...")]\` (add \`unsafe=true\` kwarg for full-shell exec; runtime opt-in still required).`
      );
      continue;
    } else if (stripped.startsWith("! ") || stripped === "!") {
      result.parseErrors.push(
        `Legacy \`!\` emit op in target '${currentTarget.name}' is no longer supported. Use \`emit(text="...")\`.`
      );
      continue;
    }
    if (kind !== null) {
      const approvedKwarg = kind === "$" ? extractApprovedKwarg(body) : void 0;
      opBucket.push({
        kind,
        body,
        ...mcpConnectorForOp !== void 0 ? { mcpConnector: mcpConnectorForOp } : {},
        ...approvedKwarg !== void 0 ? { approved: approvedKwarg } : {}
      });
      continue;
    }
    if (UNKNOWN_BLOCK_INTRODUCER_RE.test(stripped0)) {
      const keyword = stripped0.replace(/[:\s].*$/, "");
      result.parseErrors.push(
        `Unknown block-introducer '${keyword}:' in target '${currentTarget.name}'. Skillscript recognizes \`if COND:\`, \`elif COND:\`, \`else:\`, and \`foreach IT in $(LIST):\` at body scope (target-level \`else:\` is the error handler). Composition is via \`inline(skill="...")\` (data-skill inline) or \`execute_skill(name="...")\` (in-skill invocation), not block syntax.`
      );
      scopeStack.push({
        kind: "unknown-block",
        target: currentTarget,
        opsBucket: [],
        depth: lineIndent + INDENT_STEP
      });
    } else if (NO_SPACE_DISPATCH_RE.test(stripped0)) {
      const m = /^\$(\w+)/.exec(stripped0);
      const word = m?.[1] ?? "";
      result.parseErrors.push(
        `Op line \`${stripped0}\` in target '${currentTarget.name}' \u2014 \`$${word}\` is missing the space between \`$\` and the tool/connector name. Did you mean \`$ ${word} ...\` (external MCP dispatch)? \`$set\` / \`$append\` are the only no-space \`$\`-prefix ops (mutation statements).`
      );
    }
  }
  if (result.entryTarget === null && result.targets.size > 0) {
    const names = Array.from(result.targets.keys());
    result.entryTarget = names[names.length - 1] ?? null;
  }
  if (result.entryTarget !== null && !result.targets.has(result.entryTarget)) {
    result.parseErrors.push(
      `\`default: ${result.entryTarget}\` references a target that doesn't exist. Declared targets: ${result.targets.size === 0 ? "(none)" : Array.from(result.targets.keys()).map((n) => `'${n}'`).join(", ")}. Did you mean to declare \`${result.entryTarget}:\` as a target above the \`default:\` line?`
    );
  }
  if (templateLines.length > 0) {
    const joined = templateLines.join("\n").replace(/^\n+/, "").replace(/\n+$/, "");
    if (joined !== "") result.outputTemplate = joined;
  }
  if (templateContentBeforeTarget && templateContentAfterTarget) {
    result.parseErrors.push(
      `Skill has body-text-as-output template content in two places (before targets AND after targets). Pick one location: put the template either above all targets OR below them, not both. Concatenating across regions silently would hide the structural ambiguity.`
    );
  }
  return result;
}

// upstream/src/secrets.ts
var SECRET_MARKER = /\{\{\s*secret\.([A-Za-z_]\w*)\s*\}\}/g;
function countSecretMarkers(text) {
  const m = text.match(SECRET_MARKER);
  return m ? m.length : 0;
}
function extractSecretRefs(text) {
  SECRET_MARKER.lastIndex = 0;
  const names = /* @__PURE__ */ new Set();
  for (const m of text.matchAll(SECRET_MARKER)) names.add(m[1]);
  return [...names];
}
function findMalformedSecretMarkers(text) {
  const out = [];
  const anyMarker = /\{\{\s*secret\.[^}]*\}\}/g;
  for (const m of text.matchAll(anyMarker)) {
    if (!/^\{\{\s*secret\.[A-Za-z_]\w*\s*\}\}$/.test(m[0])) out.push(m[0]);
  }
  return out;
}

// upstream/src/mutation-gate.ts
var MUTATING_TOOL_PATTERN = /(?:^|_)(?:write|update|delete|remove|set|create|insert|put|patch|destroy|archive|prune|deploy|expire|consolidate|purge|reset|rotate|move|rename|drop|truncate|upsert|overwrite|clear|wipe|finalize)(?:_|$)/;
function classifyMutation(op) {
  if (op.kind === "$") {
    const toolName = op.body.split(/\s+/)[0] ?? "";
    const isDataWrite = toolName === "data_write" || /(?:^|_)data_write(?:_|$)/.test(toolName);
    if (isDataWrite) return { kind: "data_write", detail: toolName };
    if (MUTATING_TOOL_PATTERN.test(toolName)) return { kind: "mutating_tool", detail: toolName };
    return null;
  }
  if (op.kind === "file_write") {
    return { kind: "file_write", detail: op.fileParams?.path ?? "" };
  }
  return null;
}
function authorizationGranted(op, authState) {
  if (typeof op.approved === "string" && op.approved.length > 0) return true;
  if (authState.skillAutonomous) return true;
  return false;
}

// upstream/src/filters.ts
var KNOWN_FILTERS = ["url", "shell", "json", "trim", "length", "fallback", "isodate", "contains", "head", "tail", "lines", "pluck"];

// upstream/src/errors.ts
var ConnectorError = class extends Error {
  constructor(message, connector_type, implementation) {
    super(message);
    this.connector_type = connector_type;
    this.implementation = implementation;
    this.name = "ConnectorError";
  }
};
var SkillNotFoundError = class extends ConnectorError {
  constructor(skill_name, implementation) {
    super(`Skill not found: '${skill_name}'`, "skill_store", implementation);
    this.skill_name = skill_name;
    this.name = "SkillNotFoundError";
  }
};
function messageOf(err) {
  return err instanceof Error ? err.message : String(err);
}

// upstream/src/lint.ts
var STORE_UNREACHABLE_REMEDIATION = "This is a store-availability problem, not a missing skill. Check that the SkillStore substrate is reachable, then re-run lint. If `skill_list` fails the same way, that confirms the store \u2014 not the skill \u2014 is the problem; don't go looking for a deleted or renamed skill until the store answers.";
async function lint(source, options) {
  const parsed = parse(source);
  const localModelInfo = options?.localModelAliases !== void 0 ? { aliases: options.localModelAliases, modelsAvailable: options.localModelsAvailable ?? [] } : await collectLocalModelInfoFromRegistry(options?.registry);
  const ctx = {
    parsed,
    source,
    capabilityClasses: options?.classes ?? collectClassesFromRegistry(options?.registry),
    skillStore: options?.skillStore,
    hasSkillStore: options?.skillStore !== void 0,
    callSite: options?.callSite ?? "api",
    enableUnsafeShell: options?.enableUnsafeShell,
    mcpConnectorNames: options?.mcpConnectorNames ?? collectMcpConnectorNamesFromRegistry(options?.registry),
    connectorConfigErrors: options?.connectorConfigErrors ?? [],
    mcpConnectorAllowedTools: options?.mcpConnectorAllowedTools ?? collectMcpConnectorAllowedToolsFromRegistry(options?.registry),
    agentConnectorNames: options?.agentConnectorNames ?? collectAgentConnectorNamesFromRegistry(options?.registry),
    localModelAliases: localModelInfo?.aliases,
    localModelsAvailable: localModelInfo?.modelsAvailable,
    bareArrayReturnTools: options?.bareArrayReturnTools ?? [],
    shellAllowlist: options?.shellAllowlist,
    mcpConnectorStaticTools: collectMcpConnectorStaticToolsFromRegistry(options?.registry),
    mcpConnectorToolSchemas: options?.mcpConnectorToolSchemas ?? await collectMcpConnectorToolSchemasFromRegistry(options?.registry)
  };
  const findings = [];
  for (const rule of RULES) {
    const result = await rule.check(ctx);
    for (const f of result) {
      findings.push({
        ...f,
        remediation: f.remediation ?? rule.remediation
      });
    }
  }
  const sevWeight = { error: 0, warning: 1, info: 2 };
  findings.sort(
    (a, b) => sevWeight[a.severity] - sevWeight[b.severity] || a.rule.localeCompare(b.rule) || (a.block ?? "").localeCompare(b.block ?? "")
  );
  return {
    findings,
    errorCount: findings.filter((f) => f.severity === "error").length,
    warningCount: findings.filter((f) => f.severity === "warning").length,
    infoCount: findings.filter((f) => f.severity === "info").length
  };
}
var PARSE_ERROR = {
  id: "parse-error",
  severity: "error",
  description: "Any syntax error collected by the parser (catch-all for shapes not owned by a more specific tier-1 rule).",
  remediation: "Fix the grammar error per the message. Check op syntax, header form, indent levels.",
  check: (ctx) => ctx.parsed.parseErrors.filter((msg) => !/Unsupported condition|`=` is not valid in a condition|Malformed `[~>&$@!?]|is a reserved keyword|Tab characters in indentation|Mid-block indent change/.test(msg)).map((msg) => ({
    rule: "parse-error",
    severity: "error",
    message: msg
  }))
};
var NO_TARGETS = {
  id: "no-targets",
  severity: "error",
  description: "Skill defines zero targets AND no body-text-as-output template.",
  remediation: "Either declare at least one target (a name + `:` + indented op lines), or author a body-text-as-output template (prose between frontmatter and where targets would go). A template-only skill is valid \u2014 the template IS the work; the runtime renders it against `# Vars:` inputs.",
  check: (ctx) => {
    const hasTargets = ctx.parsed.targets.size > 0;
    const hasTemplate = ctx.parsed.outputTemplate !== null;
    if (!hasTargets && !hasTemplate && ctx.parsed.parseErrors.length === 0) {
      return [{
        rule: "no-targets",
        severity: "error",
        message: "Skill defines no targets and no body-text-as-output template. A skill needs either at least one target with ops, or a body template (prose between frontmatter and where targets would go)."
      }];
    }
    return [];
  }
};
var NO_ENTRY_TARGET = {
  id: "no-entry-target",
  severity: "error",
  description: "Targets exist but no entry resolved. Currently unreachable since the parser's fallback picks the last target \u2014 kept in the registry so authoring tools can introspect the rule list; a parser change that tracks `entryTargetExplicit` would activate this.",
  remediation: "Add `default: <target-name>` at the bottom of the skill.",
  check: (ctx) => {
    if (ctx.parsed.targets.size > 0 && ctx.parsed.entryTarget === null) {
      return [{
        rule: "no-entry-target",
        severity: "error",
        message: "Skill has no entry target. Declare one with `default: <target-name>`."
      }];
    }
    return [];
  }
};
var ORPHAN_TARGET = {
  id: "orphan-target",
  severity: "warning",
  description: "A target isn't reachable from the entry via the `needs:` DAG.",
  remediation: "Declare a dependency (Make-style: `b: a` makes b depend on a), change `default:`, or fold the steps into the entry target.",
  check: (ctx) => {
    const findings = [];
    if (ctx.parsed.entryTarget === null || !ctx.parsed.targets.has(ctx.parsed.entryTarget)) return findings;
    const reached = /* @__PURE__ */ new Set();
    function walk(name) {
      if (reached.has(name)) return;
      reached.add(name);
      const t = ctx.parsed.targets.get(name);
      if (!t) return;
      for (const dep of t.deps) walk(dep);
    }
    walk(ctx.parsed.entryTarget);
    for (const name of ctx.parsed.targets.keys()) {
      if (!reached.has(name)) {
        findings.push({
          rule: "orphan-target",
          severity: "warning",
          message: `Target '${name}' is not reachable from entry target '${ctx.parsed.entryTarget}'.`,
          block: name
        });
      }
    }
    return findings;
  }
};
var UNKNOWN_CAPABILITY = {
  id: "unknown-capability",
  severity: "error",
  description: "A `# Requires:` capability clause names a feature flag no registered connector class provides.",
  remediation: "Either remove the requirement, configure a connector class that provides the flag, or fix the typo in the flag name.",
  check: (ctx) => {
    if (ctx.parsed.requiredCapabilities.length === 0 || ctx.capabilityClasses === null) return [];
    const provided = buildFeatureSet(ctx.capabilityClasses);
    const findings = [];
    for (const cap of ctx.parsed.requiredCapabilities) {
      if (!provided.has(cap)) {
        findings.push({
          rule: "unknown-capability",
          severity: "error",
          message: `Skill requires capability '${cap}', but no registered connector class provides it. Available: ${provided.size === 0 ? "(none)" : Array.from(provided).sort().join(", ")}.`
        });
      }
    }
    return findings;
  }
};
var AMBIENT_VARS = [
  "NOW",
  "USER",
  "SESSION_CONTEXT",
  "TRIGGER_TYPE",
  "TRIGGER_PAYLOAD",
  "ERROR_CONTEXT"
];
var UNDECLARED_VAR = {
  id: "undeclared-var",
  severity: "error",
  description: "An op body references `$(NAME)` for a variable that's not declared in `# Vars:`/`# Requires:`, not output-bound by any op anywhere in the skill, not a foreach iterator in scope, and not a tier-1 ambient ref (NOW/USER/SESSION_CONTEXT/TRIGGER_TYPE/TRIGGER_PAYLOAD/ERROR_CONTEXT).",
  remediation: "Add the variable to `# Vars:` or `# Requires:`, or check the spelling against the declared variable list.",
  check: (ctx) => {
    const declared = new Set(AMBIENT_VARS);
    for (const v of ctx.parsed.vars) declared.add(v.name);
    for (const r of ctx.parsed.requires) declared.add(r.target);
    for (const target of ctx.parsed.targets.values()) {
      const collect = (op) => {
        if (op.setName !== void 0) declared.add(op.setName);
        if (op.outputVar !== void 0) declared.add(op.outputVar);
        if (op.foreachIter !== void 0) declared.add(op.foreachIter);
      };
      walkOps(target.ops, collect);
      if (target.elseBlock !== void 0) walkOps(target.elseBlock, collect);
    }
    const findings = [];
    for (const [targetName, target] of ctx.parsed.targets) {
      const reported = /* @__PURE__ */ new Set();
      for (const op of target.ops) {
        if (op.kind === "shell" && op.policy === "unsafe") continue;
        for (const ref of extractVarRefs(op)) {
          if (ref.includes(".")) continue;
          if (declared.has(ref)) continue;
          if (reported.has(ref)) continue;
          reported.add(ref);
          findings.push({
            rule: "undeclared-var",
            severity: "error",
            message: `Reference to undeclared variable '$(${ref})' in op of target '${targetName}'.`,
            block: targetName,
            extras: { var_name: ref }
          });
        }
      }
    }
    return findings;
  }
};
var UNKNOWN_RETURNS_REF = {
  id: "unknown-returns-ref",
  severity: "error",
  description: "A name in `# Returns:` isn't bound anywhere in the skill body \u2014 not declared in `# Vars:`/`# Requires:`, not output-bound by any op, not a foreach iterator. The skill declares an export it never produces.",
  remediation: "Bind the variable with `$set`, `-> VAR` on an op, a foreach iterator, or declare it in `# Vars:`/`# Requires:`. Or remove the name from `# Returns:` if it shouldn't be exported.",
  check: (ctx) => {
    if (ctx.parsed.returns.length === 0) return [];
    const declared = /* @__PURE__ */ new Set();
    for (const v of ctx.parsed.vars) declared.add(v.name);
    for (const r of ctx.parsed.requires) declared.add(r.target);
    for (const target of ctx.parsed.targets.values()) {
      const collect = (op) => {
        if (op.setName !== void 0) declared.add(op.setName);
        if (op.outputVar !== void 0) declared.add(op.outputVar);
        if (op.foreachIter !== void 0) declared.add(op.foreachIter);
      };
      walkOps(target.ops, collect);
      if (target.elseBlock !== void 0) walkOps(target.elseBlock, collect);
    }
    const findings = [];
    for (const name of ctx.parsed.returns) {
      if (declared.has(name)) continue;
      findings.push({
        rule: "unknown-returns-ref",
        severity: "error",
        message: `\`# Returns: ${name}\` \u2014 '${name}' isn't bound anywhere in the skill body. Bind it with \`$set ${name} = ...\` / \`-> ${name}\` on an op / a foreach iterator / \`# Vars: ${name}=...\`, or remove it from \`# Returns:\`.`,
        block: "(frontmatter)",
        extras: { referenced_name: name }
      });
    }
    return findings;
  }
};
var UNKNOWN_FILTER = {
  id: "unknown-filter",
  severity: "error",
  description: "A `$(VAR|filter)` reference uses a filter not in the registered set.",
  remediation: `Use a known filter: ${KNOWN_FILTERS.join(", ")}. Or remove the filter to substitute the raw value.`,
  check: (ctx) => {
    const knownSet = new Set(KNOWN_FILTERS);
    const findings = [];
    for (const [targetName, target] of ctx.parsed.targets) {
      const reported = /* @__PURE__ */ new Set();
      for (const op of target.ops) {
        for (const { name, filter } of extractVarRefsWithFilter(op)) {
          if (!filter || knownSet.has(filter)) continue;
          const key = `${name}|${filter}`;
          if (reported.has(key)) continue;
          reported.add(key);
          findings.push({
            rule: "unknown-filter",
            severity: "error",
            message: `Reference '$(${name}|${filter})' in target '${targetName}' uses unknown filter '${filter}'.`,
            block: targetName,
            extras: { var_name: name, filter }
          });
        }
      }
    }
    return findings;
  }
};
var MALFORMED_OP_GRAMMAR = {
  id: "malformed-op-grammar",
  severity: "error",
  description: "An op line failed parser grammar validation. Surfaces parse errors that originate from op-specific shape.",
  remediation: "Check the op's syntax against the language reference. `$ tool key=value ... -> VAR` for MCP dispatch; `verb(kwarg=value, ...) [-> VAR]` for runtime intrinsics.",
  check: (ctx) => ctx.parsed.parseErrors.filter((msg) => /Malformed `\$|Malformed function-call|Legacy `[~>&@!?]/.test(msg)).map((msg) => ({
    rule: "malformed-op-grammar",
    severity: "error",
    message: msg
  }))
};
var INVALID_CONDITIONAL_SYNTAX = {
  id: "invalid-conditional-syntax",
  severity: "error",
  description: "An `if:` / `elif:` condition uses syntax outside the supported grammar.",
  remediation: 'Use a supported shape: truthy `${REF}`; `${REF} ==/!=/</>/<=/>= "literal"` or `${REF} ==/!=/</>/<=/>= ${REF}`; `${REF} (not) in ${REF}`; composable with `and` / `or` / `not` and parens. Filters + dotted-field allowed inside `${REF}`. For field access on parsed JSON, use `$ json_parse ${VAR} -> P` then `${P.field}`.',
  check: (ctx) => ctx.parsed.parseErrors.filter((msg) => /Unsupported condition/.test(msg)).map((msg) => ({
    rule: "invalid-conditional-syntax",
    severity: "error",
    message: msg
  }))
};
var SINGLE_EQUALS = {
  id: "single-equals",
  severity: "error",
  description: "An `if:` / `elif:` condition uses single `=` for equality. Skillscript condition equality is `==` (two-character).",
  remediation: "Replace `=` with `==`. The diagnostic includes the rewritten line.",
  check: (ctx) => ctx.parsed.parseErrors.filter((msg) => /`=` is not valid in a condition; use `==`/.test(msg)).map((msg) => ({
    rule: "single-equals",
    severity: "error",
    message: msg
  }))
};
var RESERVED_KEYWORD = {
  id: "reserved-keyword",
  severity: "error",
  description: "An identifier (skill name, variable name, target name, or foreach iterator) uses a reserved keyword. Reserved words: `default`, `needs`, `if`, `elif`, `else`, `foreach`, `in`, `not`, `unsafe` (current) and `while`, `for`, `match`, `try`, `catch`, `return` (future-reserved).",
  remediation: "Rename to a non-reserved identifier. The diagnostic includes a suggested rename.",
  check: (ctx) => ctx.parsed.parseErrors.filter((msg) => / is a reserved keyword/.test(msg)).map((msg) => ({
    rule: "reserved-keyword",
    severity: "error",
    message: msg
  }))
};
var INDENTATION = {
  id: "indentation",
  severity: "error",
  description: "Indentation must be spaces-only with consistent depth within a block. Tabs and mid-block indent changes are parse errors.",
  remediation: "Replace tabs with spaces (conventional indent is 4 spaces). Within a block, every non-sub-block line must use the same indent depth.",
  check: (ctx) => ctx.parsed.parseErrors.filter((msg) => /Tab characters in indentation|Mid-block indent change/.test(msg)).map((msg) => ({
    rule: "indentation",
    severity: "error",
    message: msg
  }))
};
var UNKNOWN_SKILL_REFERENCE = {
  id: "unknown-skill-reference",
  severity: "warning",
  description: "An `&` or `$ execute_skill` op references a skill that's not present in the configured SkillStore. Lint warning (not error) since v0.3.1 \u2014 runtime throws `SkillNotFoundError` if still missing at execute time. Dedup is per-missing-skill, not per-call-site (v0.9.4.1).",
  remediation: "If this is a typo, fix the spelling against your declarations. If it's a forward reference to a skill you'll author next, this warning clears once the skill is stored. The runtime will throw `SkillNotFoundError` at execute time if the skill is still missing.",
  check: async (ctx) => {
    if (ctx.skillStore === void 0) return [];
    const findings = [];
    const byName = /* @__PURE__ */ new Map();
    for (const [targetName, target] of ctx.parsed.targets) {
      for (const ref of collectAmpRefsFromOps(target.ops)) {
        const entry = byName.get(ref.name);
        if (entry === void 0) byName.set(ref.name, { vias: /* @__PURE__ */ new Set([ref.via]), firstTarget: targetName });
        else entry.vias.add(ref.via);
      }
    }
    for (const [name, { vias, firstTarget }] of byName) {
      try {
        await ctx.skillStore.metadata(name);
      } catch (err) {
        if (!(err instanceof SkillNotFoundError)) {
          return [{
            rule: "unknown-skill-reference",
            severity: "warning",
            message: `Could not verify skill references \u2014 the SkillStore was unreachable (${messageOf(err)}). References in this skill were NOT checked.`,
            block: firstTarget,
            remediation: STORE_UNREACHABLE_REMEDIATION,
            extras: { store_unreachable: true }
          }];
        }
        const viaList = Array.from(vias).map((v) => `\`${v}\``).join(" / ");
        findings.push({
          rule: "unknown-skill-reference",
          severity: "warning",
          message: `Skill '${name}' is referenced via ${viaList} (first seen in target '${firstTarget}'), but the SkillStore has no skill by that name.`,
          block: firstTarget,
          extras: { referenced_skill: name, vias: Array.from(vias) }
        });
      }
    }
    return findings;
  }
};
var UNKNOWN_CONNECTOR = {
  id: "unknown-connector",
  severity: "error",
  description: "A `$ name.tool` op references a connector name that's not registered. Either the name is misspelled or `connectors.json` is missing an entry.",
  remediation: "Check the connector name against `connectors.json` (or whatever wired the registry). Either fix the spelling or add the entry. `runtime_capabilities()` lists the names currently wired.",
  check: (ctx) => {
    if (ctx.mcpConnectorNames === void 0) return [];
    const known = new Set(ctx.mcpConnectorNames);
    const findings = [];
    const reported = /* @__PURE__ */ new Set();
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.kind !== "$" || op.mcpConnector === void 0) return;
        const ref = op.mcpConnector;
        if (known.has(ref)) return;
        const key = `${targetName}:${ref}`;
        if (reported.has(key)) return;
        reported.add(key);
        findings.push({
          rule: "unknown-connector",
          severity: "error",
          message: `\`$ ${ref}.<tool>\` in target '${targetName}' references unknown connector '${ref}'. Wired connectors: ${known.size === 0 ? "(none)" : [...known].join(", ")}.`,
          block: targetName,
          extras: { referenced_connector: ref }
        });
      });
    }
    return findings;
  }
};
var CONNECTOR_AS_TOOL = {
  id: "connector-as-tool",
  severity: "error",
  description: "A bare `$ <connector> <tool>` op was written space-separated, but skillscript's bare-form dispatch uses the first token as the TOOL name. The connector name is being interpreted as a tool, which fails at the MCP server with a misdirecting error.",
  remediation: "Two correct forms: `$ <connector>.<tool> args ...` (dotted; explicit connector.tool routing) OR `$ <tool> args ...` (bare tool; runtime resolves to the owning connector). Don't write `$ <connector> <tool>` space-separated.",
  check: (ctx) => {
    if (ctx.mcpConnectorNames === void 0) return [];
    const known = new Set(ctx.mcpConnectorNames);
    if (known.size === 0) return [];
    const findings = [];
    const reported = /* @__PURE__ */ new Set();
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.kind !== "$" || op.mcpConnector !== void 0) return;
        const body = op.body.trimStart();
        const m = /^([a-z_][a-z0-9_-]*)\s+([A-Za-z_][\w-]*)\b(?!\s*=)/.exec(body);
        if (m === null) return;
        const firstToken = m[1];
        if (!known.has(firstToken)) return;
        const secondToken = m[2];
        const key = `${targetName}:${firstToken}`;
        if (reported.has(key)) return;
        reported.add(key);
        findings.push({
          rule: "connector-as-tool",
          severity: "error",
          message: `\`$ ${firstToken} ${secondToken} ...\` in target '${targetName}' \u2014 \`${firstToken}\` is a connector name, not a tool. Bare-form dispatch treats the first token as the tool name, so this sends \`name: "${firstToken}"\` to the server (which replies "Tool '${firstToken}' not found" \u2014 a misdirecting error). Two correct forms: \`$ ${firstToken}.${secondToken} ...\` (dotted; explicit connector.tool) OR \`$ ${secondToken} ...\` (bare tool; runtime resolves to owning connector).`,
          block: targetName,
          extras: { connector: firstToken, would_be_tool: secondToken }
        });
      });
    }
    return findings;
  }
};
var REMOTE_RESULT_NEEDS_PARSE = {
  id: "remote-result-needs-parse",
  severity: "info",
  description: "A `${R|length}` access on a value bound by a `$` dispatch. Per-MCP-server result shape varies: if the connector's server returns prose-wrapped or non-JSON text in `content[0].text`, the runtime's auto-parse falls back to the raw string and `|length` returns the string's char-count (NOT the intended array element-count). Silent-wrong is the trap.",
  remediation: "If `${R|length}` returns suspicious counts (e.g., 1394 when you expected 5), add `$ json_parse ${R} -> P` after the dispatch and access via `${P|length}`. This advisory suppresses itself when the skill already does `$ json_parse ${R}` somewhere \u2014 your defensive parse is taken as intent.",
  check: (ctx) => {
    const dollarBindings = /* @__PURE__ */ new Map();
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.kind !== "$" || op.outputVar === void 0) return;
        if (/^json_parse\b|\.json_parse\b/.test(op.body)) return;
        dollarBindings.set(op.outputVar, targetName);
      });
    }
    if (dollarBindings.size === 0) return [];
    const alreadyDefended = /* @__PURE__ */ new Set();
    for (const target of ctx.parsed.targets.values()) {
      walkOps(target.ops, (op) => {
        if (op.kind !== "$") return;
        const m = /^json_parse\s+\$[({]([A-Za-z_]\w*)/.exec(op.body);
        if (m !== null) alreadyDefended.add(m[1]);
      });
    }
    const findings = [];
    const reported = /* @__PURE__ */ new Set();
    const lengthRe = /\$[({]([A-Za-z_]\w*)\|length\b/g;
    for (const [targetName, target] of ctx.parsed.targets) {
      const scan = (s) => {
        let m;
        lengthRe.lastIndex = 0;
        while ((m = lengthRe.exec(s)) !== null) {
          const refBase = m[1];
          if (!dollarBindings.has(refBase)) continue;
          if (alreadyDefended.has(refBase)) continue;
          const key = `${targetName}:${refBase}`;
          if (reported.has(key)) continue;
          reported.add(key);
          findings.push({
            rule: "remote-result-needs-parse",
            severity: "info",
            message: `\`\${${refBase}|length}\` in target '${targetName}' takes the length of a value bound by a \`$\` dispatch. If the connector's MCP server returns prose-wrapped or non-JSON text, the runtime's auto-parse falls back to the raw string and \`|length\` returns the string's char-count instead of element-count \u2014 silent-wrong. If results look suspiciously large, add \`$ json_parse \${${refBase}} -> P\` after the dispatch and use \`\${P|length}\`.`,
            block: targetName,
            extras: { bind_var: refBase }
          });
        }
      };
      const visit = (op) => {
        if (op.body !== void 0) scan(op.body);
        if (op.setValue !== void 0) scan(op.setValue);
        if (op.foreachBody !== void 0) op.foreachBody.forEach(visit);
        if (op.ifBranches !== void 0) op.ifBranches.forEach((b) => b.body.forEach(visit));
        if (op.ifElseBody !== void 0) op.ifElseBody.forEach(visit);
      };
      target.ops.forEach(visit);
      if (target.elseBlock !== void 0) target.elseBlock.forEach(visit);
    }
    return findings;
  }
};
var UNKNOWN_LLM_MODEL = {
  id: "unknown-llm-model",
  severity: "warning",
  description: 'A `$ llm` op carries `model="X"` where X is neither a registered LocalModel alias nor a model in any registered LocalModel\'s `models_available` manifest field.',
  remediation: "Check the model name against the runtime's registered LocalModels \u2014 `runtime_capabilities()` lists every alias plus each instance's `manifest.models_available`. Either fix the typo, register the model under a runtime alias (e.g., `registry.registerLocalModel(\"<alias>\", <instance>)`), or wrap the value in a substitution if it's resolved at runtime.",
  check: (ctx) => {
    if (ctx.localModelAliases === void 0) return [];
    const known = new Set(ctx.localModelAliases);
    if (ctx.localModelsAvailable !== void 0) {
      for (const m of ctx.localModelsAvailable) known.add(m);
    }
    const findings = [];
    const reported = /* @__PURE__ */ new Set();
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.kind !== "$") return;
        const tokens = tokenizeKeywordArgs(op.body);
        const head = tokens[0];
        const isLlmDispatch = op.mcpConnector === "llm" || head === "llm" && op.mcpConnector === void 0;
        if (!isLlmDispatch) return;
        for (const tok of tokens) {
          const eq = tok.indexOf("=");
          if (eq === -1) continue;
          const key = tok.slice(0, eq).trim();
          if (key !== "model") continue;
          let value = tok.slice(eq + 1).trim();
          if (value.startsWith('"') && value.endsWith('"') || value.startsWith("'") && value.endsWith("'")) {
            value = value.slice(1, -1);
          }
          if (value === "") continue;
          if (value.includes("$(") || value.includes("${")) continue;
          if (known.has(value)) continue;
          const dedupKey = `${targetName}:${value}`;
          if (reported.has(dedupKey)) continue;
          reported.add(dedupKey);
          const knownDescr = known.size === 0 ? "(no LocalModels registered)" : [...known].sort().join(", ");
          findings.push({
            rule: "unknown-llm-model",
            severity: "warning",
            message: `\`$ llm model="${value}"\` in target '${targetName}': '${value}' matches no registered LocalModel alias and no \`models_available\` entry from any registered LocalModel. Known: ${knownDescr}.`,
            block: targetName,
            extras: { referenced_model: value }
          });
        }
      });
    }
    return findings;
  }
};
var LLM_KWARG_SURFACE = /* @__PURE__ */ new Set([
  "prompt",
  "maxTokens",
  "model",
  "timeout",
  "approved",
  "fallback"
]);
var RESERVED_DISPATCH_KWARGS = /* @__PURE__ */ new Set(["timeout", "approved"]);
var UNKNOWN_LLM_ARG = {
  id: "unknown-llm-arg",
  severity: "warning",
  description: "A `$ llm` op carries a kwarg outside the canonical surface (`prompt`/`maxTokens`/`model`/`timeout`/`approved`/`fallback`). Provider-API kwargs (e.g., `temperature=`) silently dropped by the bridge.",
  remediation: "Drop the kwarg, or substitute the canonical equivalent. The closed surface is documented under `$ llm` in the language reference. If your substrate accepts additional kwargs, configure them at the LocalModel adapter layer (e.g., construct an OpenAILocalModel with `defaultTemperature: 0.7`) \u2014 kwargs from the skill body must match the substrate-neutral contract.",
  check: (ctx) => {
    const findings = [];
    const reported = /* @__PURE__ */ new Set();
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.kind !== "$") return;
        const tokens = tokenizeKeywordArgs(op.body);
        const head = tokens[0];
        const isLlmDispatch = op.mcpConnector === "llm" || head === "llm" && op.mcpConnector === void 0;
        if (!isLlmDispatch) return;
        for (const tok of tokens) {
          const eq = tok.indexOf("=");
          if (eq === -1) continue;
          const key = tok.slice(0, eq).trim();
          if (LLM_KWARG_SURFACE.has(key)) continue;
          const dedupKey = `${targetName}:${key}`;
          if (reported.has(dedupKey)) continue;
          reported.add(dedupKey);
          findings.push({
            rule: "unknown-llm-arg",
            severity: "warning",
            message: `\`$ llm\` in target '${targetName}' carries unknown kwarg '${key}'. Canonical surface: ${[...LLM_KWARG_SURFACE].sort().join(", ")}.`,
            block: targetName,
            extras: { kwarg: key }
          });
        }
      });
    }
    return findings;
  }
};
var DATA_READ_KWARG_SURFACE = /* @__PURE__ */ new Set([
  "mode",
  "query",
  "limit",
  "connector",
  "fallback",
  "domain_tags",
  "filters",
  "min_confidence"
]);
var UNKNOWN_DATA_READ_ARG = {
  id: "unknown-data-read-arg",
  severity: "warning",
  description: "A `$ data_read` op carries a kwarg outside the canonical surface (`mode`/`query`/`limit`/`connector`/`fallback`/`domain_tags`/`filters`/`min_confidence`).",
  remediation: "Drop the kwarg, or substitute the canonical equivalent. The closed surface is documented under `$ data_read` in the language reference. Substrate-specific filters belong inside the `filters={...}` object literal, not as top-level kwargs.",
  check: (ctx) => {
    const findings = [];
    const reported = /* @__PURE__ */ new Set();
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.kind !== "$") return;
        const tokens = tokenizeKeywordArgs(op.body);
        const head = tokens[0];
        const isDataReadDispatch = op.mcpConnector === "data_read" || head === "data_read" && op.mcpConnector === void 0;
        if (!isDataReadDispatch) return;
        for (const tok of tokens) {
          const eq = tok.indexOf("=");
          if (eq === -1) continue;
          const key = tok.slice(0, eq).trim();
          if (DATA_READ_KWARG_SURFACE.has(key)) continue;
          const dedupKey = `${targetName}:${key}`;
          if (reported.has(dedupKey)) continue;
          reported.add(dedupKey);
          findings.push({
            rule: "unknown-data-read-arg",
            severity: "warning",
            message: `\`$ data_read\` in target '${targetName}' carries unknown kwarg '${key}'. Canonical surface: ${[...DATA_READ_KWARG_SURFACE].sort().join(", ")}.`,
            block: targetName,
            extras: { kwarg: key }
          });
        }
      });
    }
    return findings;
  }
};
var DISALLOWED_TOOL = {
  id: "disallowed-tool",
  severity: "error",
  description: "A `$ name.tool` op references a tool not permitted by the connector's `allowed_tools` allowlist.",
  remediation: "Either rewrite the skill to use a tool that's in the allowlist, or update `connectors.json` to grant access. The runtime refuses disallowed dispatch even if lint is bypassed (defense-in-depth).",
  check: (ctx) => {
    if (ctx.mcpConnectorAllowedTools.size === 0) return [];
    const findings = [];
    const reported = /* @__PURE__ */ new Set();
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.kind !== "$" || op.mcpConnector === void 0) return;
        const ref = op.mcpConnector;
        const allowed = ctx.mcpConnectorAllowedTools.get(ref);
        if (allowed === void 0) return;
        const m = /^([A-Za-z_][\w:-]*)/.exec(op.body);
        if (m === null) return;
        const toolName = m[1];
        if (allowed.includes(toolName)) return;
        const key = `${targetName}:${ref}:${toolName}`;
        if (reported.has(key)) return;
        reported.add(key);
        findings.push({
          rule: "disallowed-tool",
          severity: "error",
          message: `\`$ ${ref}.${toolName}\` in target '${targetName}' is not in the allowlist for connector '${ref}'. ${allowed.length === 0 ? "Allowlist is empty (connector configured but no tools permitted)." : `Allowed: ${allowed.join(", ")}.`} Either rewrite or grant access in connectors.json.`,
          block: targetName,
          extras: { connector: ref, tool: toolName, allowed }
        });
      });
    }
    return findings;
  }
};
var UNKNOWN_TOOL_ON_CONNECTOR = {
  id: "unknown-tool-on-connector",
  severity: "error",
  description: "A qualified `$ ref.tool` op references a tool not declared on the connector class's static surface.",
  remediation: "Use a tool from the connector's declared list (see `runtime_capabilities()` for the wired connector and its class). If the tool genuinely exists on the connector but isn't in the static list, that's a connector-class bug \u2014 file as such; for now use bare-form `$ tool ...` if the name-match dispatch reaches the right connector.",
  check: (ctx) => {
    if (ctx.mcpConnectorStaticTools.size === 0) return [];
    const findings = [];
    const reported = /* @__PURE__ */ new Set();
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.kind !== "$" || op.mcpConnector === void 0) return;
        const ref = op.mcpConnector;
        const declared = ctx.mcpConnectorStaticTools.get(ref);
        if (declared === void 0 || declared === null) return;
        const m = /^([A-Za-z_][\w:-]*)/.exec(op.body);
        if (m === null) return;
        const toolName = m[1];
        if (declared.includes(toolName)) return;
        const allowed = ctx.mcpConnectorAllowedTools.get(ref);
        if (allowed !== void 0 && !allowed.includes(toolName)) return;
        const key = `${targetName}:${ref}:${toolName}`;
        if (reported.has(key)) return;
        reported.add(key);
        findings.push({
          rule: "unknown-tool-on-connector",
          severity: "error",
          message: `\`$ ${ref}.${toolName}\` in target '${targetName}' \u2014 tool '${toolName}' is not declared on connector '${ref}'. Declared tools: ${declared.length === 0 ? "(none)" : declared.join(", ")}. Use a declared tool, or wire a different connector that supports '${toolName}'.`,
          block: targetName,
          extras: { connector: ref, tool: toolName, declared_tools: declared }
        });
      });
    }
    return findings;
  }
};
var UNVERIFIED_QUALIFIED_TOOL = {
  id: "unverified-qualified-tool",
  severity: "info",
  description: "A qualified `$ ref.tool` op against a connector class without a static tool surface \u2014 can't validate at compile time.",
  remediation: "Verify the tool exists on the connector before relying on this. RemoteMcpConnector adopters can use `runtime_capabilities()` to inspect the upstream `tools/list`; class authors can implement `staticTools()` to lift this validation into lint.",
  check: (ctx) => {
    if (ctx.mcpConnectorStaticTools.size === 0) return [];
    const findings = [];
    const reported = /* @__PURE__ */ new Set();
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.kind !== "$" || op.mcpConnector === void 0) return;
        const ref = op.mcpConnector;
        if (ctx.mcpConnectorStaticTools.get(ref) !== null) return;
        const m = /^([A-Za-z_][\w:-]*)/.exec(op.body);
        if (m === null) return;
        const toolName = m[1];
        if (ctx.mcpConnectorToolSchemas.get(ref)?.has(toolName)) return;
        const key = `${targetName}:${ref}:${toolName}`;
        if (reported.has(key)) return;
        reported.add(key);
        findings.push({
          rule: "unverified-qualified-tool",
          severity: "info",
          message: `\`$ ${ref}.${toolName}\` in target '${targetName}' \u2014 connector '${ref}' doesn't declare its tool surface statically; can't validate at compile time. Verify the tool exists on the connector; runtime will fail with a connector-specific error if it doesn't.`,
          block: targetName,
          extras: { connector: ref, tool: toolName }
        });
      });
    }
    return findings;
  }
};
function connectorArgLintInfo(ctx, op) {
  if (op.kind !== "$" || op.mcpConnector === void 0) return null;
  const byTool = ctx.mcpConnectorToolSchemas.get(op.mcpConnector);
  if (byTool === void 0) return null;
  const m = /^([A-Za-z_][\w:-]*)\s*([\s\S]*)$/.exec(op.body);
  if (m === null) return null;
  const toolName = m[1];
  const descriptor = byTool.get(toolName);
  if (descriptor === void 0 || descriptor.inputSchema === void 0) return null;
  const argNames = [];
  for (const tok of tokenizeKeywordArgs(m[2] ?? "")) {
    const eq = tok.indexOf("=");
    if (eq === -1) continue;
    const k = tok.slice(0, eq).trim();
    if (k !== "" && !RESERVED_DISPATCH_KWARGS.has(k)) argNames.push(k);
  }
  return { connector: op.mcpConnector, toolName, argNames, inputSchema: descriptor.inputSchema };
}
var UNKNOWN_CONNECTOR_ARG = {
  id: "unknown-connector-arg",
  severity: "warning",
  description: "A qualified `$ ref.tool arg=...` op passes an argument name the connector tool's inputSchema doesn't declare.",
  remediation: "Use an argument the tool declares (see `runtime_capabilities` for the connector tool's schema), or remove the unrecognized one. If the tool genuinely accepts it, the upstream inputSchema may be incomplete \u2014 verify before relying on it.",
  check: (ctx) => {
    if (ctx.mcpConnectorToolSchemas.size === 0) return [];
    const findings = [];
    const reported = /* @__PURE__ */ new Set();
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        const info = connectorArgLintInfo(ctx, op);
        if (info === null) return;
        const props = info.inputSchema.properties;
        if (props === null || typeof props !== "object") return;
        if (info.inputSchema.additionalProperties === true) return;
        const valid = new Set(Object.keys(props));
        for (const arg of info.argNames) {
          if (valid.has(arg)) continue;
          const key = `${targetName}:${info.connector}:${info.toolName}:${arg}`;
          if (reported.has(key)) continue;
          reported.add(key);
          findings.push({
            rule: "unknown-connector-arg",
            severity: "warning",
            message: `\`$ ${info.connector}.${info.toolName}\` in target '${targetName}' passes arg '${arg}', which isn't in the tool's input schema. Declared args: ${[...valid].join(", ") || "(none)"}.`,
            block: targetName,
            extras: { connector: info.connector, tool: info.toolName, arg, declared_args: [...valid] }
          });
        }
      });
    }
    return findings;
  }
};
var MISSING_REQUIRED_CONNECTOR_ARG = {
  id: "missing-required-connector-arg",
  severity: "warning",
  description: "A qualified `$ ref.tool` op omits an argument the connector tool's inputSchema marks required.",
  remediation: "Supply the required argument(s). See `runtime_capabilities` for the tool's schema (its `required` list).",
  check: (ctx) => {
    if (ctx.mcpConnectorToolSchemas.size === 0) return [];
    const findings = [];
    const reported = /* @__PURE__ */ new Set();
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        const info = connectorArgLintInfo(ctx, op);
        if (info === null) return;
        const requiredRaw = info.inputSchema.required;
        if (!Array.isArray(requiredRaw)) return;
        const provided = new Set(info.argNames);
        const missing = requiredRaw.filter((r) => typeof r === "string" && !provided.has(r));
        if (missing.length === 0) return;
        const key = `${targetName}:${info.connector}:${info.toolName}:${missing.join(",")}`;
        if (reported.has(key)) return;
        reported.add(key);
        findings.push({
          rule: "missing-required-connector-arg",
          severity: "warning",
          message: `\`$ ${info.connector}.${info.toolName}\` in target '${targetName}' is missing required arg(s): ${missing.join(", ")}.`,
          block: targetName,
          extras: { connector: info.connector, tool: info.toolName, missing }
        });
      });
    }
    return findings;
  }
};
var BARE_FORM_INTRINSICS = /* @__PURE__ */ new Set(["execute_skill", "json_parse"]);
var UNWIRED_PRIMARY_CONNECTOR = {
  id: "unwired-primary-connector",
  severity: "error",
  description: "A bare `$ TOOL` op (no connector prefix) routes only to (a) a runtime-intrinsic op or (b) a wired connector whose name matches the op name. v0.16.0 removed the `primary` fallback \u2014 substrate-specific MCP tools require named form `$ <connector>.<tool>`.",
  remediation: "Use named form `$ <connector>.<tool>` for substrate-specific MCP dispatch (e.g., `$ amp.amp_olsen_task` instead of `$ amp_olsen_task`). Bare form is reserved for runtime intrinsics (`execute_skill`, `json_parse`) and typed-contract ops where the tool name matches a wired connector (e.g., `$ llm prompt=...` if `llm` is wired).",
  check: (ctx) => {
    if (ctx.mcpConnectorNames === void 0) return [];
    const findings = [];
    const groups = /* @__PURE__ */ new Map();
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.kind !== "$" || op.mcpConnector !== void 0) return;
        const m = /^([A-Za-z_][\w:-]*)/.exec(op.body);
        if (m === null) return;
        const toolName = m[1];
        if (BARE_FORM_INTRINSICS.has(toolName)) return;
        if (ctx.mcpConnectorNames.includes(toolName)) return;
        const key = `${targetName}:${toolName}`;
        const hasFallback = op.fallback !== void 0;
        const existing = groups.get(key);
        if (existing === void 0) {
          groups.set(key, { targetName, toolName, allFallback: hasFallback });
        } else if (!hasFallback) {
          existing.allFallback = false;
        }
      });
    }
    for (const { targetName, toolName, allFallback } of groups.values()) {
      const wired = ctx.mcpConnectorNames.length === 0 ? "(none)" : ctx.mcpConnectorNames.join(", ");
      if (allFallback) {
        findings.push({
          rule: "unwired-primary-connector",
          severity: "info",
          message: `\`$ ${toolName}\` in target '${targetName}': connector isn't wired (wired: ${wired}), but every call site declares \`(fallback: ...)\`. Tier-1 lint demoted \u2014 at runtime, the fallback value binds when the dispatch errors, so the skill keeps working without the real connector.`,
          block: targetName,
          extras: { tool: toolName, hasFallback: true }
        });
      } else {
        findings.push({
          rule: "unwired-primary-connector",
          severity: "error",
          message: `\`$ ${toolName}\` in target '${targetName}' is bare-form but '${toolName}' is not a runtime intrinsic AND doesn't match any wired MCP connector. Bare form is reserved for typed-contract / intrinsic ops. Use named form \`$ <connector>.${toolName}\` for substrate-specific MCP dispatch. Wired connectors: ${wired}.`,
          block: targetName,
          extras: { tool: toolName }
        });
      }
    }
    return findings;
  }
};
var UNKNOWN_CONNECTOR_CLASS = {
  id: "unknown-connector-class",
  severity: "error",
  description: "`connectors.json` references a connector class that's not in the closed-set class registry (v0.4.0).",
  remediation: "Use one of the known classes (see `runtime_capabilities()` for the list shipped in this runtime). Plugin-style runtime-arbitrary class loading is deliberately out of scope; future classes ship via CHANGELOG-tracked additions to the registry.",
  check: (ctx) => ctx.connectorConfigErrors.filter((msg) => /unknown connector class/.test(msg)).map((msg) => ({
    rule: "unknown-connector-class",
    severity: "error",
    message: msg
  }))
};
var UNPARSED_JSON_FIELD_ACCESS = {
  id: "unparsed-json-field-access",
  severity: "info",
  description: "Op text contains `$(VAR|json_parse).field` \u2014 the `|json_parse` filter was removed in v0.3.3.",
  remediation: 'Replace with `$ json_parse $(VAR) -> P` then access `$(P.field)`. The op binds the parsed structure so dotted descent works in conditions + emit. See help({topic: "ops"}).',
  check: (ctx) => {
    const findings = [];
    const BAD = /\$(?:\([^)]*\|\s*json_parse\s*\)|\{[^}]*\|\s*json_parse\s*\})\.([A-Za-z_]\w*)/;
    const reportIfMatches = (text, targetName) => {
      const m = BAD.exec(text);
      if (m === null) return;
      findings.push({
        rule: "unparsed-json-field-access",
        severity: "info",
        message: `In target '${targetName}': \`$(...|json_parse).${m[1]}\` \u2014 the \`|json_parse\` filter was removed in v0.3.3. Replace with \`$ json_parse $(VAR) -> P\` then \`$(P.${m[1]})\`.`,
        block: targetName
      });
    };
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.body !== void 0) reportIfMatches(op.body, targetName);
        if (op.foreachList !== void 0) reportIfMatches(op.foreachList, targetName);
        if (op.ifBranches !== void 0) {
          for (const b of op.ifBranches) reportIfMatches(b.cond, targetName);
        }
        if (op.ampParams !== void 0) {
          for (const v of Object.values(op.ampParams.args)) reportIfMatches(v, targetName);
        }
      });
    }
    return findings;
  }
};
var UNKNOWN_TEMPLATE_REFERENCE = {
  id: "unknown-template-reference",
  severity: "warning",
  description: "`# Templates: <name>` references a skill that's not present in the configured SkillStore. Lint warning (not error) since v0.3.1 \u2014 runtime throws on delivery if still missing.",
  remediation: "If this is a typo, fix the spelling. If it's a forward reference, the warning clears once the template skill is stored. Delivery throws if the template is still missing at runtime.",
  check: async (ctx) => {
    if (ctx.skillStore === void 0) return [];
    if (ctx.parsed.templates.length === 0) return [];
    const findings = [];
    for (const name of ctx.parsed.templates) {
      try {
        await ctx.skillStore.metadata(name);
      } catch (err) {
        if (!(err instanceof SkillNotFoundError)) {
          return [{
            rule: "unknown-template-reference",
            severity: "warning",
            message: `Could not verify template references \u2014 the SkillStore was unreachable (${messageOf(err)}). \`# Templates:\` references were NOT checked.`,
            remediation: STORE_UNREACHABLE_REMEDIATION,
            extras: { store_unreachable: true }
          }];
        }
        findings.push({
          rule: "unknown-template-reference",
          severity: "warning",
          message: `Skill references template '${name}' via \`# Templates:\`, but the SkillStore has no skill by that name.`,
          extras: { referenced_skill: name }
        });
      }
    }
    return findings;
  }
};
var DISABLED_SKILL_REFERENCE = {
  id: "disabled-skill-reference",
  severity: "error",
  description: "An `&` op references a skill whose `# Status:` is `disabled`.",
  remediation: "Re-enable the target skill via `update_status`, or remove the reference. Disabled skills are intentionally not compose-able to surface deprecation paths.",
  check: async (ctx) => {
    if (ctx.skillStore === void 0) return [];
    const findings = [];
    const checked = /* @__PURE__ */ new Set();
    for (const [targetName, target] of ctx.parsed.targets) {
      for (const ref of collectAmpRefsFromOps(target.ops)) {
        if (checked.has(ref.name)) continue;
        checked.add(ref.name);
        try {
          const meta = await ctx.skillStore.metadata(ref.name);
          if (meta.status === "Disabled") {
            findings.push({
              rule: "disabled-skill-reference",
              severity: "error",
              message: `Skill '${targetName}' references '${ref.name}' via \`${ref.via}\` which is disabled.`,
              block: targetName,
              extras: { referenced_skill: ref.name, via: ref.via, target_status: meta.status }
            });
          }
        } catch {
        }
      }
    }
    return findings;
  }
};
var CREDENTIAL_KEY_PATTERN = /\b(api[_-]?key|token|secret|password|passwd|pwd|auth(?:[_-]?token)?|access[_-]?token|bearer|client[_-]?secret|private[_-]?key|signing[_-]?key|refresh[_-]?token|connection[_-]?string|vault[_-]?token|db[_-]?password)\s*[:=]/i;
var CREDENTIAL_VALUE_PATTERN = /(?:Bearer\s+[A-Za-z0-9_.~+/=-]{20,}|\bsk-[A-Za-z0-9_-]{20,}|\bghp_[A-Za-z0-9]{20,}|\beyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)/;
function findsCredential(text) {
  return CREDENTIAL_KEY_PATTERN.test(text) || CREDENTIAL_VALUE_PATTERN.test(text);
}
var CREDENTIAL_IN_ARGS = {
  id: "credential-in-args",
  severity: "warning",
  description: "An op or `# Vars:` default appears to carry credential-like content. Credentials don't belong in skill source.",
  remediation: "Move credentials to per-connector config (env vars in connectors.json, mounted secrets). Skill source should reference operator-managed values via `# Requires: user-var:NAME -> VAR`, not embed them.",
  check: (ctx) => {
    const findings = [];
    const reported = /* @__PURE__ */ new Set();
    const emit = (where, snippet, block) => {
      const key = `${where}:${snippet.slice(0, 60)}`;
      if (reported.has(key)) return;
      reported.add(key);
      findings.push({
        rule: "credential-in-args",
        severity: "warning",
        message: `${where}: credential-like content detected ('${snippet.slice(0, 60).replace(/\n/g, " ")}${snippet.length > 60 ? "..." : ""}').`,
        ...block !== void 0 ? { block } : {}
      });
    };
    for (const v of ctx.parsed.vars) {
      if (v.default !== void 0 && findsCredential(v.default)) {
        emit(`# Vars: ${v.name} default`, v.default);
      }
    }
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.body !== void 0 && findsCredential(op.body)) {
          emit(`Op '${op.kind}' in target '${targetName}'`, op.body, targetName);
        }
        if (op.setValue !== void 0 && findsCredential(op.setValue)) {
          emit(`'${op.kind}' value in target '${targetName}'`, op.setValue, targetName);
        }
      });
    }
    return findings;
  }
};
function isBuiltinNonSinkDollar(op) {
  if (op.kind !== "$" || op.mcpConnector !== void 0) return false;
  const tool = /^([A-Za-z_][\w:-]*)/.exec(op.body.trimStart())?.[1];
  return tool === "execute_skill" || tool === "json_parse";
}
function secretSinkText(op) {
  if (op.kind === "shell") return `${op.body ?? ""} ${op.argv?.join(" ") ?? ""}`;
  if (op.kind === "$" && !isBuiltinNonSinkDollar(op)) return op.body ?? "";
  return "";
}
function secretNonSinkText(op) {
  const parts = [];
  const bodyIsSink = op.kind === "shell" || op.kind === "$" && !isBuiltinNonSinkDollar(op);
  if (!bodyIsSink && op.body) parts.push(op.body);
  if (op.setValue !== void 0) parts.push(op.setValue);
  if (op.foreachList !== void 0) parts.push(op.foreachList);
  if (op.fallback !== void 0) parts.push(op.fallback);
  if (op.ifBranches !== void 0) for (const b of op.ifBranches) parts.push(b.cond);
  return parts.join(" ");
}
var SECRET_USE_ONLY = {
  id: "secret-use-only",
  severity: "error",
  description: "A `{{secret.NAME}}` marker appears outside a secret sink (a `shell(...)` op or a `$ connector.tool` dispatch). Secrets are use-only: the runtime injects the value at the sink and never lets it reach a readable, bindable, or emittable surface.",
  remediation: 'Use the secret only inside a `shell(command="... {{secret.NAME}} ...")` op or a `$ connector.tool arg={{secret.NAME}}` dispatch. Never put it in `$set`, `emit`, a condition, a `# Output:` template, a `file_*`/`notify` op, or an op `(fallback: ...)` \u2014 those would expose the value.',
  check: (ctx) => {
    const findings = [];
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        for (const name of extractSecretRefs(secretNonSinkText(op))) {
          findings.push({
            rule: "secret-use-only",
            severity: "error",
            block: targetName,
            message: `Secret marker {{secret.${name}}} appears in a '${op.kind}' op position that is not a secret sink. A secret may only be injected into a shell(...) op or a '$ connector.tool' dispatch \u2014 never where its value could be read, bound, or emitted.`
          });
        }
      });
    }
    if (ctx.parsed.outputTemplate !== null) {
      for (const name of extractSecretRefs(ctx.parsed.outputTemplate)) {
        findings.push({
          rule: "secret-use-only",
          severity: "error",
          message: `Secret marker {{secret.${name}}} appears in the body-text output template. A secret value must never reach an output surface; reference it only inside a shell(...) or '$ connector.tool' sink op.`
        });
      }
    }
    let accounted = 0;
    for (const [, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        accounted += countSecretMarkers(secretSinkText(op)) + countSecretMarkers(secretNonSinkText(op));
      });
    }
    if (ctx.parsed.outputTemplate !== null) accounted += countSecretMarkers(ctx.parsed.outputTemplate);
    const bodyMarkerCount = ctx.source.split("\n").filter((line) => !line.trimStart().startsWith("#")).reduce((n, line) => n + countSecretMarkers(line), 0);
    if (bodyMarkerCount - accounted > 0) {
      findings.push({
        rule: "secret-use-only",
        severity: "error",
        message: `A {{secret.\u2026}} marker appears outside any recognized op (e.g. a malformed \`emit {{secret.X}}\` without parentheses, or a dropped line). A secret may only be used inside a shell(...) op or a '$ connector.tool' dispatch.`
      });
    }
    return findings;
  }
};
var SECRET_UNDECLARED = {
  id: "secret-undeclared",
  severity: "error",
  description: "A `{{secret.NAME}}` marker is used without a matching `# Requires: secret.NAME` declaration. Secrets are declared before use so an approver sees which credentials the skill reaches.",
  remediation: "Add `# Requires: secret.NAME` to the frontmatter for every secret the skill references.",
  check: (ctx) => {
    const declared = new Set(ctx.parsed.secretRequires);
    const findings = [];
    const seen = /* @__PURE__ */ new Set();
    const checkText = (text, block) => {
      for (const name of extractSecretRefs(text)) {
        if (declared.has(name) || seen.has(name)) continue;
        seen.add(name);
        findings.push({
          rule: "secret-undeclared",
          severity: "error",
          message: `Secret marker {{secret.${name}}} is used but not declared. Add \`# Requires: secret.${name}\` to the frontmatter so an approver can see which secrets this skill reaches.`,
          ...block !== void 0 ? { block } : {}
        });
      }
    };
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        checkText(secretSinkText(op), targetName);
        checkText(secretNonSinkText(op), targetName);
      });
    }
    if (ctx.parsed.outputTemplate !== null) checkText(ctx.parsed.outputTemplate);
    return findings;
  }
};
var SECRET_DYNAMIC_NAME = {
  id: "secret-dynamic-name",
  severity: "error",
  description: "A `{{secret.\u2026}}` marker has a non-literal name (e.g. `{{secret.${VAR}}}`) or is otherwise malformed. The secret name must be a compile-time literal so the declare-before-spend gate and the approver-visible `# Requires` reach cannot be evaded by building the name at runtime.",
  remediation: "Use a literal secret name: `{{secret.NAME}}` where NAME matches a `# Requires: secret.NAME` declaration. Do not interpolate (`{{secret.${VAR}}}`) \u2014 the runtime refuses dynamically-named secrets.",
  check: (ctx) => {
    const findings = [];
    const seen = /* @__PURE__ */ new Set();
    const scan = (text, block) => {
      for (const bad of findMalformedSecretMarkers(text)) {
        if (seen.has(bad)) continue;
        seen.add(bad);
        findings.push({
          rule: "secret-dynamic-name",
          severity: "error",
          message: `Malformed/dynamic secret marker '${bad}' \u2014 the secret name must be a compile-time literal (\`{{secret.NAME}}\`), not interpolated or built at runtime.`,
          ...block !== void 0 ? { block } : {}
        });
      }
    };
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        scan(secretSinkText(op), targetName);
        scan(secretNonSinkText(op), targetName);
      });
    }
    if (ctx.parsed.outputTemplate !== null) scan(ctx.parsed.outputTemplate);
    return findings;
  }
};
var UNKNOWN_FILE_ENCODING = {
  id: "unknown-file-encoding",
  severity: "warning",
  description: "A `file_read(..., encoding=...)` op names an encoding other than `utf8` or `base64`. Caught at compile so a typo (e.g. `bas64`) is a lint line, not a failed run.",
  remediation: 'Use `encoding="utf8"` (default, text) or `encoding="base64"` (raw bytes \u2192 base64, for binary files inlined into an API payload).',
  check: (ctx) => {
    const findings = [];
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.kind !== "file_read") return;
        const enc = op.fileParams?.encoding;
        if (enc === void 0 || enc === "utf8" || enc === "base64" || /\$[({]/.test(enc)) return;
        findings.push({
          rule: "unknown-file-encoding",
          severity: "warning",
          message: `file_read encoding '${enc}' is not recognized \u2014 use "utf8" or "base64".`,
          block: targetName
        });
      });
    }
    return findings;
  }
};
var SPACE_SEPARATED_VARS = {
  id: "space-separated-vars",
  severity: "warning",
  description: "A `# Vars:` entry name contains whitespace \u2014 `# Vars:` is comma-separated, so a space-separated list collapses into a single malformed variable name (the rest are silently lost).",
  remediation: 'Separate variables with commas: `# Vars: A, B, C` (not `# Vars: A B C`). Defaults still use `=`: `# Vars: A="x", B`.',
  check: (ctx) => {
    const findings = [];
    for (const v of ctx.parsed.vars) {
      if (/\s/.test(v.name)) {
        findings.push({
          rule: "space-separated-vars",
          severity: "warning",
          message: `\`# Vars:\` entry '${v.name}' contains whitespace \u2014 looks space-separated. \`# Vars:\` is comma-separated; only commas split declarations. Did you mean \`${v.name.trim().split(/\s+/).join(", ")}\`?`
        });
      }
    }
    return findings;
  }
};
var STATUS_DISABLED = {
  id: "status-disabled",
  severity: "error",
  description: "The skill being compiled is `# Status: Disabled`. Disabled skills don't compile.",
  remediation: "Transition the skill to `approved` or `draft` via `update_status` before compiling, or revisit whether the skill should be disabled.",
  check: (ctx) => {
    if (ctx.parsed.status !== "Disabled") return [];
    return [{
      rule: "status-disabled",
      severity: "error",
      message: `Skill '${ctx.parsed.name ?? "(unnamed)"}' is \`# Status: Disabled\` and cannot be compiled.`
    }];
  }
};
var CIRCULAR_DEPENDENCY = {
  id: "circular-dependency",
  severity: "error",
  description: "The target dependency DAG has a cycle, OR a `&` skill-reference chain has one.",
  remediation: "Break the cycle by restructuring the dependency graph or extracting shared logic into a separate skill.",
  check: (ctx) => {
    const findings = [];
    if (ctx.parsed.entryTarget === null) return findings;
    const visiting = /* @__PURE__ */ new Set();
    const visited = /* @__PURE__ */ new Set();
    function visit(name, path) {
      if (visiting.has(name)) {
        const cycleStart = path.indexOf(name);
        const cycle = cycleStart >= 0 ? [...path.slice(cycleStart), name] : [name];
        findings.push({
          rule: "circular-dependency",
          severity: "error",
          message: `Dependency cycle in targets: ${cycle.join(" \u2192 ")}.`,
          extras: { cycle }
        });
        return true;
      }
      if (visited.has(name)) return false;
      visiting.add(name);
      const target = ctx.parsed.targets.get(name);
      if (target) {
        for (const dep of target.deps) {
          if (visit(dep, [...path, name])) {
            visiting.delete(name);
            return true;
          }
        }
      }
      visiting.delete(name);
      visited.add(name);
      return false;
    }
    visit(ctx.parsed.entryTarget, []);
    return findings;
  }
};
var MISSING_DEPENDENCY = {
  id: "missing-dependency",
  severity: "error",
  description: "A `needs:` clause references a target that's not declared in this skill.",
  remediation: "Add the target definition, or remove the reference. Targets are declared as `<name>: [deps]` at the top level of a skill.",
  check: (ctx) => {
    const findings = [];
    for (const [name, target] of ctx.parsed.targets) {
      for (const dep of target.deps) {
        if (!ctx.parsed.targets.has(dep)) {
          findings.push({
            rule: "missing-dependency",
            severity: "error",
            message: `Target '${name}' depends on '${dep}', which isn't declared in this skill.`,
            block: name,
            extras: { missing_dep: dep }
          });
        }
      }
    }
    return findings;
  }
};
var MISSING_SKILLSTORE_FOR_DATA_REF = {
  id: "missing-skillstore-for-data-ref",
  severity: "error",
  description: "Skill body uses `&` to reference another skill, but no SkillStore was provided to compile/lint. Data-skill inlining is silently skipped \u2014 the `&` op survives into the runtime, which rejects it.",
  remediation: "Pass a SkillStore via `compile()` / `lint()` options, or via the CLI environment. Without it, references can't resolve.",
  check: (ctx) => {
    if (ctx.hasSkillStore) return [];
    const findings = [];
    for (const [targetName, target] of ctx.parsed.targets) {
      for (const op of target.ops) {
        if (op.kind === "inline") {
          findings.push({
            rule: "missing-skillstore-for-data-ref",
            severity: "error",
            message: `Skill references skill '${op.ampParams?.skillName ?? "(unknown)"}' via \`inline(...)\`, but lint was invoked without a SkillStore (call site: ${ctx.callSite}). Data-skill inlining will silently skip; the \`inline\` op will survive into the runtime and error.`,
            block: targetName,
            extras: { call_site: ctx.callSite }
          });
          return findings;
        }
      }
    }
    return findings;
  }
};
var DEPRECATED_QUESTION = {
  id: "deprecated-question",
  severity: "warning",
  description: "Skill uses bare `?` (deprecated). The implicit-context reasoning form makes behavior depend on context not visible in the skill source. Compile-error in v1.x.",
  remediation: 'Rewrite as `~ prompt="<explicit reasoning task>" -> VAR`. Use the explicit prompt to capture what the implicit `?` was doing ("decide whether to escalate", "classify this input", etc.).',
  check: (ctx) => {
    const findings = [];
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.kind === "?") {
          const varName = op.outputVar ?? "VAR";
          findings.push({
            rule: "deprecated-question",
            severity: "warning",
            message: `\`?\` op in target '${targetName}' is deprecated (compile-error in v1.x). rewrite as: \`~ prompt="<explicit reasoning task>" -> ${varName}\``,
            block: targetName
          });
        }
      });
    }
    return findings;
  }
};
var SHELL_QUOTED_VAR_IN_COMMAND = {
  id: "shell-quoted-var-in-command",
  severity: "warning",
  description: "A `shell(command=\"... '${VAR}' ...\")` op has a `${VAR}` (or `$(VAR)`) substitution wrapped in single or double quotes inside the structural-spawn command body. The quotes-around-substitution pattern is fragile: it works for simple values but breaks when the substituted value contains quote characters itself (the structural tokenizer gets confused).",
  remediation: 'Use the explicit argv form: `shell(argv=["<binary>", "<arg1>", "${VAR}", ...]) ` \u2014 each element is exactly one argv token, no tokenization, no quoting, no shell. Substitution happens per element and the result does NOT get re-split. Strictly safer than `unsafe=true` and matches author intent for args-with-spaces.',
  check: (ctx) => {
    const findings = [];
    const QUOTED_VAR_RE = /(['"])\$[({][A-Za-z_]\w*(?:\.\w+|\|[a-z_]+)*[)}]\1/g;
    for (const [targetName, target] of ctx.parsed.targets) {
      const reported = /* @__PURE__ */ new Set();
      walkOps(target.ops, (op) => {
        if (op.kind !== "shell" || op.policy === "unsafe" || op.argv !== void 0) return;
        let m;
        QUOTED_VAR_RE.lastIndex = 0;
        while ((m = QUOTED_VAR_RE.exec(op.body)) !== null) {
          const ref = m[0];
          if (reported.has(ref)) continue;
          reported.add(ref);
          findings.push({
            rule: "shell-quoted-var-in-command",
            severity: "warning",
            message: `\`${ref}\` in \`shell(command=...)\` of target '${targetName}': quotes around the substitution don't reliably protect spaces in the substituted value (the structural tokenizer respects quotes literally \u2014 works for simple values, fragile when the value contains quote characters). Use \`shell(argv=[...]) \` for explicit-token-list dispatch \u2014 each element is one argv token, no tokenization, no quoting, no shell.`,
            block: targetName,
            extras: { quoted_ref: ref }
          });
        }
      });
    }
    return findings;
  }
};
var UNSAFE_SHELL_AMBIGUOUS_SUBST = {
  id: "unsafe-shell-ambiguous-subst",
  severity: "warning",
  description: "An `@ unsafe` op body contains `$(NAME)` where NAME isn't a declared skillscript variable. Collides with bash's `$(command)` command-substitution syntax.",
  remediation: "Use `$$(...)` to send the `$(...)` literally to bash (command-substitution), or `$(KNOWN_VAR)` to reference a declared skillscript variable.",
  check: (ctx) => {
    const declared = /* @__PURE__ */ new Set();
    for (const v of ctx.parsed.vars) declared.add(v.name);
    for (const r of ctx.parsed.requires) declared.add(r.target);
    for (const target of ctx.parsed.targets.values()) {
      const collect = (op) => {
        if (op.setName !== void 0) declared.add(op.setName);
        if (op.outputVar !== void 0) declared.add(op.outputVar);
        if (op.foreachIter !== void 0) declared.add(op.foreachIter);
      };
      walkOps(target.ops, collect);
      if (target.elseBlock !== void 0) walkOps(target.elseBlock, collect);
    }
    const findings = [];
    const REF_RE = /(?<!\$)\$\(([^)]+)\)/g;
    for (const [targetName, target] of ctx.parsed.targets) {
      const reported = /* @__PURE__ */ new Set();
      walkOps(target.ops, (op) => {
        if (op.kind !== "shell" || op.policy !== "unsafe") return;
        const re = new RegExp(REF_RE.source, "g");
        let m;
        while ((m = re.exec(op.body)) !== null) {
          const inner = m[1];
          const trimmed = inner.trim();
          if (/^[A-Za-z_]\w*$/.test(trimmed) && declared.has(trimmed)) continue;
          if (trimmed.includes(".")) continue;
          if (AMBIENT_VARS.includes(trimmed)) continue;
          if (reported.has(inner)) continue;
          reported.add(inner);
          findings.push({
            rule: "unsafe-shell-ambiguous-subst",
            severity: "warning",
            message: `\`$(${inner})\` in \`@ unsafe\` body of target '${targetName}' is ambiguous \u2014 either send literally to bash via \`$$(${inner})\`, or use a declared skillscript variable.`,
            block: targetName,
            extras: { ref: inner }
          });
        }
      });
    }
    return findings;
  }
};
var UNSAFE_SHELL_UNESCAPED_SUBST = {
  id: "unsafe-shell-unescaped-subst",
  severity: "warning",
  description: "An `unsafe=true` shell op interpolates a declared variable into a bash command body without the `|shell` escape filter. Variable values containing whitespace or shell metacharacters break the command or become injectable.",
  remediation: "Add the `|shell` filter on every interpolation: `${VAR|shell}` produces a single bash-quoted token. The filter exists for exactly this case \u2014 it's the canonical escape for unsafe-shell substitution.",
  check: (ctx) => {
    const declared = /* @__PURE__ */ new Set();
    for (const v of ctx.parsed.vars) declared.add(v.name);
    for (const r of ctx.parsed.requires) declared.add(r.target);
    for (const target of ctx.parsed.targets.values()) {
      const collect = (op) => {
        if (op.setName !== void 0) declared.add(op.setName);
        if (op.outputVar !== void 0) declared.add(op.outputVar);
        if (op.foreachIter !== void 0) declared.add(op.foreachIter);
      };
      walkOps(target.ops, collect);
      if (target.elseBlock !== void 0) walkOps(target.elseBlock, collect);
    }
    const findings = [];
    const REF_RE = /(?<!\$)\$(?:\{([^|}\s]+)((?:\|\s*[A-Za-z_]\w*(?:\s*:\s*"[^"]*")?)*)\}|\(([^|)\s]+)((?:\|\s*[A-Za-z_]\w*(?:\s*:\s*"[^"]*")?)*)\))/g;
    for (const [targetName, target] of ctx.parsed.targets) {
      const reported = /* @__PURE__ */ new Set();
      walkOps(target.ops, (op) => {
        if (op.kind !== "shell" || op.policy !== "unsafe") return;
        const re = new RegExp(REF_RE.source, "g");
        let m;
        while ((m = re.exec(op.body)) !== null) {
          const varName = m[1] ?? m[3];
          const chain = m[2] ?? m[4] ?? "";
          if (varName.includes(".")) continue;
          if (AMBIENT_VARS.includes(varName)) continue;
          if (!declared.has(varName)) continue;
          if (/\|\s*shell\b/.test(chain)) continue;
          if (reported.has(varName)) continue;
          reported.add(varName);
          findings.push({
            rule: "unsafe-shell-unescaped-subst",
            severity: "warning",
            message: `\`\${${varName}}\` interpolated into \`shell(command=..., unsafe=true)\` body in target '${targetName}' without the \`|shell\` escape filter. Variable values with spaces or shell metacharacters will break the command or become injectable. Rewrite as \`\${${varName}|shell}\`.`,
            block: targetName,
            extras: { var_name: varName }
          });
        }
      });
    }
    return findings;
  }
};
var UNSAFE_SHELL_OP = {
  id: "unsafe-shell-op",
  severity: "warning",
  description: "Skill uses `@ unsafe` (opt-in full-shell exec). Requires human review every time.",
  remediation: "Confirm the operator deployment has `runtime.enable_unsafe_shell = true` and the shell content is reviewed. Prefer the default `@ <binary> <args>` form (structured-spawn sandbox) when the work can decompose to single binaries.",
  check: (ctx) => {
    const findings = [];
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.kind === "shell" && op.policy === "unsafe") {
          findings.push({
            rule: "unsafe-shell-op",
            severity: "warning",
            message: `\`@ unsafe\` shell op in target '${targetName}': '${op.body.slice(0, 60)}${op.body.length > 60 ? "..." : ""}'`,
            block: targetName
          });
        }
      });
    }
    return findings;
  }
};
var UNSAFE_SHELL_DISABLED = {
  id: "unsafe-shell-disabled",
  severity: "error",
  description: "Skill uses `@ unsafe`, but the runtime was configured with `enableUnsafeShell: false`. The op will refuse at first fire.",
  remediation: "Either set `enableUnsafeShell: true` on the runtime (after reviewing the shell content), or refactor the `@ unsafe` op to use the structured `@ <binary> <args>` form (sandboxed, no bash).",
  check: (ctx) => {
    if (ctx.enableUnsafeShell !== false) return [];
    const findings = [];
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.kind === "shell" && op.policy === "unsafe") {
          findings.push({
            rule: "unsafe-shell-disabled",
            severity: "error",
            message: `\`@ unsafe\` op in target '${targetName}' would refuse at runtime: \`enableUnsafeShell\` is false. Command: '${op.body.slice(0, 60)}${op.body.length > 60 ? "..." : ""}'`,
            block: targetName
          });
        }
      });
    }
    return findings;
  }
};
var SHELL_BINARY_NOT_ALLOWED = {
  id: "shell-binary-not-allowed",
  severity: "error",
  description: 'A `shell(command="X ...")` or `shell(argv=["X", ...])` op\'s binary `X` is not in the operator\'s shell allowlist. The runtime refuses the op at execution time.',
  remediation: "Refactor the skill to use an already-permitted binary, or ask the operator to add this one to the shell allowlist. If you are an agent, do NOT edit `.env` or `skillscript.config.json` yourself \u2014 the allowlist is a human-operator boundary; surface the need to the operator. (For the operator: `SKILLSCRIPT_SHELL_ALLOWLIST` env var or `shellAllowlist` in `skillscript.config.json`; `skillfile shell-audit` lists what the corpus uses.) Reminder: lint is a local advisory against your author-env allowlist; runtime enforcement is authoritative.",
  check: (ctx) => {
    if (ctx.shellAllowlist === void 0) return [];
    const findings = [];
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.kind !== "shell") return;
        let binary;
        if (op.policy === "unsafe") {
          binary = "bash";
        } else if (op.argv !== void 0 && op.argv.length > 0) {
          const first = op.argv[0];
          binary = first.startsWith("${") || first.startsWith("$(") ? null : first;
        } else {
          binary = firstShellToken(op.body);
        }
        if (binary === null) return;
        if (ctx.shellAllowlist.includes(binary)) return;
        const displayed = op.policy === "unsafe" ? "bash" : binary;
        findings.push({
          rule: "shell-binary-not-allowed",
          severity: "error",
          message: `\`shell\` op in target '${targetName}': binary '${displayed}' is not in the configured allowlist (${ctx.shellAllowlist.length === 0 ? "empty list" : ctx.shellAllowlist.join(", ")}). ${op.policy === "unsafe" ? "Unsafe-mode shell runs as `bash -c`; 'bash' must be on the allowlist to permit ANY unsafe shell." : ""}`,
          block: targetName,
          extras: { binary: displayed, policy: op.policy ?? "safe" }
        });
      });
    }
    return findings;
  }
};
function firstShellToken(body) {
  const trimmed = body.trim();
  if (trimmed.length === 0) return null;
  if (trimmed.startsWith("${") || trimmed.startsWith("$(")) return null;
  const match = /^([^\s]+)/.exec(trimmed);
  return match === null ? null : match[1];
}
var UNCONFIRMED_MUTATION = {
  id: "unconfirmed-mutation",
  severity: "warning",
  description: 'A mutation-class op runs without author authorization. Mutation classes: `$ tool` with mutating-name shape (write/update/delete/...); `$ data_write` MCP dispatch; `file_write(...)` function-call op. Silent when the skill declares `# Autonomous: true` or when the op carries `approved="reason"` per-op authorization.',
  remediation: 'Two ways to authorize: (1) add `# Autonomous: true` at the skill header for cron/agent-fired skills; (2) pass `approved="reason"` kwarg on the mutation op itself (any non-empty string; presence is what matters, value not parsed semantically).',
  check: (ctx) => {
    const skillAutonomous = ctx.parsed.autonomous === true;
    if (skillAutonomous) return [];
    const findings = [];
    for (const [targetName, target] of ctx.parsed.targets) {
      const authState = { skillAutonomous };
      for (const op of target.ops) {
        if (authorizationGranted(op, authState)) continue;
        const classification = classifyMutation(op);
        if (classification === null) continue;
        if (classification.kind === "file_write") {
          findings.push({
            rule: "unconfirmed-mutation",
            severity: "warning",
            message: `\`file_write(path="${classification.detail}")\` in target '${targetName}' is a mutation op without authorization. Add \`approved="..."\` kwarg or declare \`# Autonomous: true\`.`,
            block: targetName,
            extras: { op_kind: "file_write", path: classification.detail }
          });
        } else {
          findings.push({
            rule: "unconfirmed-mutation",
            severity: "warning",
            message: `\`$\` op in target '${targetName}' invokes '${classification.detail}' (mutating shape) without authorization. Add \`approved="..."\` kwarg or declare \`# Autonomous: true\`.`,
            block: targetName,
            extras: { tool_name: classification.detail }
          });
        }
      }
    }
    return findings;
  }
};
var DRAFT_WITH_TRIGGER = {
  id: "draft-with-trigger",
  severity: "warning",
  description: "Skill has `# Status: Draft` but declares triggers. Draft skills shouldn't be fire-able autonomously.",
  remediation: "Promote to `approved` once tested, or remove the trigger declarations until the skill is ready.",
  check: (ctx) => {
    if (ctx.parsed.status !== "Draft" || ctx.parsed.triggers.length === 0) return [];
    return [{
      rule: "draft-with-trigger",
      severity: "warning",
      message: `Skill is \`# Status: Draft\` but declares ${ctx.parsed.triggers.length} trigger(s). Draft skills won't fire \u2014 promote or drop the triggers.`
    }];
  }
};
var REFERENCE_TO_DISABLED_SKILL = {
  id: "reference-to-disabled-skill",
  severity: "warning",
  description: "An `&` op references a skill whose `# Status:` is `disabled`. Tier-2 warning to surface deprecation paths without breaking existing references.",
  remediation: "Plan a migration off the disabled skill. Existing references resolve; new authoring should pick a non-disabled target.",
  check: async (ctx) => {
    if (ctx.skillStore === void 0) return [];
    const findings = [];
    const checked = /* @__PURE__ */ new Set();
    for (const [targetName, target] of ctx.parsed.targets) {
      for (const ref of collectAmpRefsFromOps(target.ops)) {
        if (checked.has(ref.name)) continue;
        checked.add(ref.name);
        try {
          const meta = await ctx.skillStore.metadata(ref.name);
          if (meta.status === "Disabled") {
            findings.push({
              rule: "reference-to-disabled-skill",
              severity: "warning",
              message: `Target '${targetName}' references '${ref.name}' via \`${ref.via}\` which is disabled.`,
              block: targetName,
              extras: { referenced_skill: ref.name, via: ref.via }
            });
          }
        } catch {
        }
      }
    }
    return findings;
  }
};
var NO_DEFAULT_TARGET = {
  id: "missing-default-target",
  severity: "error",
  description: "Skill has no explicit `default:` declaration. The parser falls back to the last declared target as the entry point, but the implicit shape is a footgun \u2014 the entry point is invisible without reading the bottom of the source.",
  remediation: "Add `default: <target-name>` at the bottom of the skill to make the entry point explicit. The fallback is preserved for back-compat but the implicit form is no longer supported.",
  check: (ctx) => {
    if (ctx.parsed.targets.size === 0) return [];
    if (ctx.parsed.entryTargetExplicit) return [];
    return [{
      rule: "missing-default-target",
      severity: "error",
      message: "Skill has no explicit `default:` declaration. Entry point resolves via fallback (last declared target). Add `default: <target-name>` to make the entry point explicit."
    }];
  }
};
var COLON_KWARG_SYNTAX = {
  id: "colon-kwarg-syntax",
  severity: "error",
  description: "Op body uses `key:value` colon syntax for a kwarg. The canonical kwarg form is `key=value`.",
  remediation: "Rewrite as `key=value` (equals sign). Colon-style is reserved for `(fallback: ...)` trailers and frontmatter keys; it's not valid in kwarg position.",
  check: (ctx) => {
    const findings = [];
    const reported = /* @__PURE__ */ new Set();
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.kind !== "$") return;
        const stripped = op.body.replace(/"[^"]*"/g, '""').replace(/'[^']*'/g, "''").replace(/\[[^\]]*\]/g, "[]").replace(/\{[^}]*\}/g, "{}");
        const re = /(?:^|\s)([A-Za-z_]\w*)\s*:\s*[^\s:][^\s]*/g;
        let m;
        while ((m = re.exec(stripped)) !== null) {
          const key = m[1];
          if (key === "fallback") continue;
          const findingKey = `${targetName}:${op.body}:${key}`;
          if (reported.has(findingKey)) continue;
          reported.add(findingKey);
          findings.push({
            rule: "colon-kwarg-syntax",
            severity: "error",
            message: `\`${op.body.slice(0, 40)}${op.body.length > 40 ? "..." : ""}\` in target '${targetName}' \u2014 kwarg \`${key}:\` uses colon syntax. Rewrite as \`${key}=...\` (the canonical kwarg form is \`key=value\`).`,
            block: targetName,
            extras: { kwarg: key }
          });
        }
      });
    }
    return findings;
  }
};
var VARS_SPACE_SEPARATED = {
  id: "vars-space-separated",
  severity: "warning",
  description: "A `# Vars:` declaration's default value looks like it contains a space-separated additional declaration (e.g. `# Vars: A=1 B=2`). The parser requires comma-separated declarations; the second 'var' was absorbed into the first var's default, leaving the second name undeclared.",
  remediation: 'Use commas to separate declarations: `# Vars: A=1, B=2`. If the whitespace is intentional (a default value containing a space), wrap the value in quotes: `# Vars: NAME="Bob Jones"`.',
  check: (ctx) => {
    const findings = [];
    for (const v of ctx.parsed.vars) {
      if (v.default === void 0) continue;
      const stripped = v.default.replace(/"[^"]*"/g, '""').replace(/'[^']*'/g, "''");
      const m = /\s+([A-Za-z_]\w*)\s*=/.exec(stripped);
      if (m === null) continue;
      const suspectName = m[1];
      findings.push({
        rule: "vars-space-separated",
        severity: "warning",
        message: `\`# Vars: ${v.name}=${v.default}\` \u2014 the substring \` ${suspectName}=\` looks like a space-separated additional declaration. \`# Vars:\` requires comma-separated declarations; did you mean \`# Vars: ${v.name}=..., ${suspectName}=...\`? '${suspectName}' is undeclared because the parser absorbed it into ${v.name}'s default value.`,
        extras: { vars_var: v.name, vars_suspect: suspectName }
      });
    }
    return findings;
  }
};
var DUPLICATE_SKILL_NAME = {
  id: "duplicate-skill-name",
  severity: "info",
  description: "Another skill in the SkillStore has the same name as this one. Risk of authoring confusion.",
  remediation: "Rename one of the skills. Unique names per substrate; conflicts surface as ambiguous-name errors at load time.",
  check: async (ctx) => {
    if (ctx.skillStore === void 0 || ctx.parsed.name === null) return [];
    const matches = await ctx.skillStore.query();
    const dupes = matches.filter((m) => m.name === ctx.parsed.name);
    if (dupes.length <= 1) return [];
    return [{
      rule: "duplicate-skill-name",
      severity: "info",
      message: `${dupes.length} skills in the SkillStore share the name '${ctx.parsed.name}'.`
    }];
  }
};
var PLUGIN_COLLISION = {
  id: "plugin-collision",
  severity: "info",
  description: "The same plugin name resolves in both filesystem and npm \u2014 operator should confirm which wins per the resolution-order config.",
  remediation: "Set `plugins.resolution_order` in config.toml to commit to a precedence order, or remove the duplicate.",
  check: () => {
    return [];
  }
};
var UNUSED_AUGMENTING_HEADER = {
  id: "unused-augmenting-header",
  severity: "warning",
  description: "`# Event-type:` set on a skill that has no `agent:` or `template:` output declaration. The field flows to `DeliveryMeta.event_type`; without an agent-bound output it doesn't reach a substrate.",
  remediation: "Either add an agent-bound output (`# Output: agent: <name>` or `# Output: template: <name>`) so the event_type fires, or remove `# Event-type:` from the frontmatter if the skill is genuinely Headless.",
  check: (ctx) => {
    const hasAgentBoundOutput = ctx.parsed.outputs.some(
      (o) => o.kind === "agent" || o.kind === "template"
    );
    if (hasAgentBoundOutput) return [];
    const findings = [];
    if (ctx.parsed.eventType !== null) {
      findings.push({
        rule: "unused-augmenting-header",
        severity: "warning",
        message: "`# Event-type:` is set but this skill has no `agent:` or `template:` output \u2014 the value won't reach any agent."
      });
    }
    return findings;
  }
};
var OUTPUT_AGENT_TARGET_NO_EMIT = {
  id: "output-agent-target-no-emit",
  severity: "warning",
  description: "`# Output: agent: <name>` or `# Output: template: <name>` declared but skill has no `emit()` ops AND no body-text-as-output template; delivery fires with empty content.",
  remediation: 'Author a body-text-as-output template (prose between the frontmatter and the first target), OR add at least one `emit(text="...")` op so the skill produces content for the lifecycle hook delivery. If the skill produces no agent-targeted output, remove the `# Output:` header.',
  check: (ctx) => {
    const findings = [];
    const agentBoundOutputs = ctx.parsed.outputs.filter(
      (o) => (o.kind === "agent" || o.kind === "template") && o.target !== void 0
    );
    if (agentBoundOutputs.length === 0) return findings;
    if (ctx.parsed.outputTemplate !== null) return findings;
    let hasEmit = false;
    for (const [, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.kind === "emit") hasEmit = true;
      });
      if (hasEmit) break;
    }
    if (hasEmit) return findings;
    for (const decl of agentBoundOutputs) {
      findings.push({
        rule: "output-agent-target-no-emit",
        severity: "warning",
        message: `\`# Output: ${decl.kind}: ${decl.target}\` declared but skill has no \`emit()\` ops AND no body-text-as-output template; delivery fires with empty content.`
      });
    }
    return findings;
  }
};
var SKILL_NAME_COLLISION = {
  id: "skill-name-collision",
  severity: "info",
  description: "A skill with this name already exists in the SkillStore. `skill_write` will reject unless `overwrite=true` is passed.",
  remediation: "If you intended to replace the existing skill, pass `overwrite=true` to `skill_write`. If not, rename the skill (change the `# Skill:` header value).",
  check: async (ctx) => {
    if (ctx.skillStore === void 0) return [];
    if (ctx.parsed.name === null) return [];
    if (ctx.callSite === "cli") return [];
    try {
      const stored = await ctx.skillStore.load(ctx.parsed.name);
      if (stored.source === ctx.source) return [];
      return [{
        rule: "skill-name-collision",
        severity: "info",
        message: `Skill '${ctx.parsed.name}' already exists in the SkillStore with a different body. \`skill_write\` will reject without \`overwrite=true\`. Rename, or pass \`overwrite=true\` intentionally.`
      }];
    } catch {
      return [];
    }
  }
};
var SET_JSON_LITERAL_ADVISORY = {
  id: "set-json-literal-advisory",
  severity: "info",
  description: "`$set VAR = [{...}]` binds the literal string form, not a parsed JSON structure. Skillscript's `$set` is literal-only \u2014 JS-class object/array literals don't auto-parse.",
  remediation: "If you need a parsed structure, use `$ json_parse '[{...}]' -> VAR` (parses the JSON and binds the structured value). If literal string accumulation is the intent, the current `$set` behavior is fine \u2014 this advisory just clarifies the semantic.",
  check: (ctx) => {
    const findings = [];
    const reported = /* @__PURE__ */ new Set();
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.kind !== "$set") return;
        const value = op.setValue ?? "";
        if (!/^\s*\[\s*\{/.test(value)) return;
        const key = `${targetName}:${op.setName}`;
        if (reported.has(key)) return;
        reported.add(key);
        findings.push({
          rule: "set-json-literal-advisory",
          severity: "info",
          message: `\`$set ${op.setName} = [{...}]\` in target '${targetName}' binds the literal string form, not parsed JSON. If you need a structured array of objects, use \`$ json_parse '[{...}]' -> ${op.setName}\` instead.`,
          block: targetName
        });
      });
    }
    return findings;
  }
};
var UNEXPORTED_FINAL_VAR_ACCESS = {
  id: "unexported-final-var-access",
  severity: "warning",
  description: "A `${R.final_vars.X}` reference accesses a name not declared in the called skill's `# Returns:` header. The runtime filter drops the value, so the reference raises UnresolvedVariableError at runtime (it does NOT silently render empty).",
  remediation: "Add `X` to the called skill's `# Returns:` header (to export it), or remove the access (if you meant `${R.outputs.text}` or another always-exported field).",
  check: async (ctx) => {
    if (ctx.skillStore === void 0) return [];
    const bindings = /* @__PURE__ */ new Map();
    for (const target of ctx.parsed.targets.values()) {
      walkOps(target.ops, (op) => {
        if (op.kind !== "$" || op.outputVar === void 0) return;
        if (!/^execute_skill\b/.test(op.body)) return;
        const m = /\b(?:skill_name|name)\s*=\s*(?:"([^"]+)"|'([^']+)'|([A-Za-z_][\w-]*))/.exec(op.body);
        if (m === null) return;
        const skillName = m[1] ?? m[2] ?? m[3];
        if (skillName === void 0 || skillName === "") return;
        bindings.set(op.outputVar, skillName);
      });
    }
    if (bindings.size === 0) return [];
    const returnsCache = /* @__PURE__ */ new Map();
    const loadReturns = async (skillName) => {
      if (returnsCache.has(skillName)) return returnsCache.get(skillName);
      let result;
      try {
        const loaded = await ctx.skillStore.load(skillName);
        const parsed = parse(loaded.source);
        result = new Set(parsed.returns);
      } catch {
        result = null;
      }
      returnsCache.set(skillName, result);
      return result;
    };
    const findings = [];
    const reported = /* @__PURE__ */ new Set();
    const ALWAYS_EXPORTED = /* @__PURE__ */ new Set(["skill_name", "outputs", "transcript", "errors", "target_order", "fallbacks", "agent_delivery_receipts", "final_vars"]);
    const reExplicit = /\$[({]([A-Za-z_]\w*)\.final_vars\.([A-Za-z_]\w*)/g;
    const reTopLevel = /\$[({]([A-Za-z_]\w*)\.([A-Za-z_]\w*)/g;
    for (const [targetName, target] of ctx.parsed.targets) {
      const scanString = async (s) => {
        const localMatches = [];
        let m;
        reExplicit.lastIndex = 0;
        while ((m = reExplicit.exec(s)) !== null) {
          localMatches.push({ bindVar: m[1], fieldName: m[2], raw: m[0], via: "final_vars" });
        }
        reTopLevel.lastIndex = 0;
        while ((m = reTopLevel.exec(s)) !== null) {
          if (m[2] === "final_vars") continue;
          if (ALWAYS_EXPORTED.has(m[2])) continue;
          localMatches.push({ bindVar: m[1], fieldName: m[2], raw: m[0], via: "top-level" });
        }
        for (const { bindVar, fieldName, raw, via } of localMatches) {
          if (!bindings.has(bindVar)) continue;
          const calledSkill = bindings.get(bindVar);
          const returns = await loadReturns(calledSkill);
          if (returns === null) continue;
          if (returns.has(fieldName)) continue;
          const key = `${targetName}:${raw}`;
          if (reported.has(key)) continue;
          reported.add(key);
          const declared = returns.size === 0 ? "(none \u2014 skill has no `# Returns:` header)" : `[${Array.from(returns).join(", ")}]`;
          const remediation = via === "top-level" ? `Add '${fieldName}' to '${calledSkill}'\`s \`# Returns:\` (declared returns access via \`\${${bindVar}.<name>}\` top-level), or use \`\${${bindVar}.outputs.text}\` for the always-exported emission stream.` : `Add '${fieldName}' to '${calledSkill}'\`s \`# Returns:\` or use \`\${${bindVar}.outputs.text}\` for the always-exported emission stream.`;
          findings.push({
            rule: "unexported-final-var-access",
            severity: "warning",
            message: `\`${raw}...}\` in target '${targetName}' accesses '${fieldName}' on the result of \`execute_skill\` to '${calledSkill}', but '${fieldName}' isn't in that skill's \`# Returns:\` (declared: ${declared}). The runtime filter drops it, so the reference raises UnresolvedVariableError at runtime (loud, not silent). ${remediation}`,
            block: targetName,
            extras: { bind_var: bindVar, called_skill: calledSkill, field: fieldName, declared_returns: Array.from(returns), access_path: via }
          });
        }
      };
      const collect = async (op) => {
        if (op.body !== void 0) await scanString(op.body);
        if (op.setValue !== void 0) await scanString(op.setValue);
      };
      const walkAsync = async (ops) => {
        for (const op of ops) {
          await collect(op);
          if (op.foreachBody !== void 0) await walkAsync(op.foreachBody);
          if (op.ifBranches !== void 0) for (const b of op.ifBranches) await walkAsync(b.body);
          if (op.ifElseBody !== void 0) await walkAsync(op.ifElseBody);
        }
      };
      await walkAsync(target.ops);
      if (target.elseBlock !== void 0) await walkAsync(target.elseBlock);
    }
    return findings;
  }
};
var UNSET_TEMPLATE_VAR = {
  id: "unset-template-var",
  severity: "error",
  description: "A `${VAR}` reference in the body-text-as-output template doesn't resolve to a declared `# Vars:` / `# Requires:` input, an ambient ref, or a `$set` / `->` binding anywhere in the skill body. Substitution will render empty \u2014 the published output silently drops the value.",
  remediation: "Add VAR to `# Vars:`, bind it via `$set VAR = ...` or `<op> -> VAR` in a target's compute block, or check the spelling against the declared / bound variable list.",
  check: (ctx) => {
    if (ctx.parsed.outputTemplate === null) return [];
    const declared = new Set(AMBIENT_VARS);
    for (const v of ctx.parsed.vars) declared.add(v.name);
    for (const r of ctx.parsed.requires) declared.add(r.target);
    for (const target of ctx.parsed.targets.values()) {
      const collect = (op) => {
        if (op.setName !== void 0) declared.add(op.setName);
        if (op.outputVar !== void 0) declared.add(op.outputVar);
        if (op.foreachIter !== void 0) declared.add(op.foreachIter);
      };
      walkOps(target.ops, collect);
      if (target.elseBlock !== void 0) walkOps(target.elseBlock, collect);
    }
    const findings = [];
    const reported = /* @__PURE__ */ new Set();
    const re = /\$[({]([A-Za-z_]\w*)/g;
    let m;
    while ((m = re.exec(ctx.parsed.outputTemplate)) !== null) {
      const ref = m[1];
      if (declared.has(ref)) continue;
      if (reported.has(ref)) continue;
      reported.add(ref);
      findings.push({
        rule: "unset-template-var",
        severity: "error",
        message: `Output template references undeclared variable \`\${${ref}}\` \u2014 substitution will render empty at runtime. Declare it in \`# Vars:\` or bind it via \`$set\` / \`-> ${ref}\` in a target.`,
        extras: { var_name: ref }
      });
    }
    return findings;
  }
};
var TEMPLATE_LOOKS_LIKE_TARGET = {
  id: "template-looks-like-target",
  severity: "warning",
  description: "A line in the body-text-as-output template region is shaped like a target header (bare `<word>:` alone on its line, no content after colon, no following indented op-block). Parser treats it as template prose under the Pin 4 disambiguation rule, but the shape is ambiguous to a reader.",
  remediation: "If you meant a target, add an indented op-block on the next line. If you meant template prose (e.g. a section header), add content after the colon (`Summary: today's outlook`) or rephrase to disambiguate.",
  check: (ctx) => {
    const findings = [];
    for (const lineNum of ctx.parsed.templateAmbiguousLines) {
      findings.push({
        rule: "template-looks-like-target",
        severity: "warning",
        message: `Line ${lineNum}: a bare \`<word>:\` shape in the output template could read as a target header. Parser treats it as template prose (no following op-block), but the ambiguity is worth disambiguating: add content after the colon, rephrase, or indent an op-block to make it a real target.`,
        extras: { line: lineNum }
      });
    }
    return findings;
  }
};
var BODY_TEMPLATE_DETECTED = {
  id: "body-template-detected",
  severity: "info",
  description: "Non-blank, non-`#` lines between the frontmatter and the first target were captured as a body-text-as-output template, BUT the template has no `${...}` interpolations AND the skill declares no text-consuming `# Output:` kind. The lines may have been intended as informal documentation.",
  remediation: "If the lines are intentional output template, add at least one `${VAR}` interpolation OR an explicit `# Output: text` / `# Output: agent: <name>` declaration. If they were intended as documentation, prefix with `#` so the parser treats them as comments.",
  check: (ctx) => {
    if (ctx.parsed.outputTemplate === null) return [];
    if (/\$[({][A-Za-z_]/.test(ctx.parsed.outputTemplate)) return [];
    const hasTextConsumingDecl = ctx.parsed.outputs.some((d) => d.kind === "text" || d.kind === "agent" || d.kind === "template" || d.kind === "file");
    if (hasTextConsumingDecl) return [];
    return [{
      rule: "body-template-detected",
      severity: "info",
      message: "Body-text-as-output template captured, but it has no `${...}` interpolations and the skill declares no text-consuming `# Output:` kind. If the lines were intended as documentation, prefix them with `#` to mark as comments; otherwise add an interpolation or a `# Output:` declaration to confirm intent."
    }];
  }
};
var EMIT_WITH_TEMPLATE = {
  id: "emit-with-template",
  severity: "info",
  description: "Skill defines both a body-text-as-output template AND `emit(text=...)` calls. Under v0.19.4 complementary-channels semantics, the template owns canonical output (`outputs.text` / agent delivery payload); `emit()` entries feed the transcript only.",
  remediation: "Confirm intent: if you want emit() to populate canonical output, remove the body template. If you want the template to populate canonical output and emit() to keep populating the transcript (debug log, reasoning trace), no change needed \u2014 this is the intended semantic.",
  check: (ctx) => {
    if (ctx.parsed.outputTemplate === null) return [];
    const outputKinds = ctx.parsed.outputs.length === 0 ? ["text"] : ctx.parsed.outputs.map((d) => d.kind);
    const hasTextLike = outputKinds.some((k) => k === "text" || k === "agent" || k === "template" || k === "file");
    if (!hasTextLike) return [];
    let hasEmit = false;
    for (const target of ctx.parsed.targets.values()) {
      walkOps(target.ops, (op) => {
        if (op.kind === "emit") hasEmit = true;
      });
      if (target.elseBlock !== void 0) walkOps(target.elseBlock, (op) => {
        if (op.kind === "emit") hasEmit = true;
      });
      if (hasEmit) break;
    }
    if (!hasEmit) return [];
    return [{
      rule: "emit-with-template",
      severity: "info",
      message: "Skill has both a body-text-as-output template and `emit(text=...)` calls. Under v0.19.4 complementary-channels semantics, the template owns canonical output (`outputs.text` / agent delivery payload); `emit()` entries feed the transcript only. If you want emit() to be the canonical output, remove the template; otherwise this is the intended pattern."
    }];
  }
};
var TRANSCRIPT_FOOTGUN = {
  id: "transcript-footgun",
  severity: "warning",
  description: "Substitution ref `${VAR.transcript}` against a composition-result var renders as a JSON-ish array string, not the human-readable text the field name suggests. The child skill's emissions are an array.",
  remediation: "Bind the value you need explicitly in the child skill (e.g., `$set RESULT_TEXT = ...` followed by access via `${R.final_vars.RESULT_TEXT}`). For joined text, use `${R.outputs.text}` (single-string output) or iterate `foreach LINE in ${R.transcript}:` to consume per-line.",
  check: (ctx) => {
    const findings = [];
    const reported = /* @__PURE__ */ new Set();
    const re = /\$[({][A-Za-z_]\w*\.transcript[)}]/g;
    const scanString = (s, targetName) => {
      let m;
      while ((m = re.exec(s)) !== null) {
        const key = `${targetName}:${m[0]}`;
        if (reported.has(key)) continue;
        reported.add(key);
        findings.push({
          rule: "transcript-footgun",
          severity: "warning",
          message: `Substitution ref \`${m[0]}\` in target '${targetName}' renders as a JSON-ish array, not human-readable text. \`transcript\` is the child skill's emissions array. Use \`final_vars.NAMED_VAR\` (bind explicitly in child), \`outputs.text\` (joined string), or iterate via \`foreach\`.`,
          block: targetName
        });
      }
    };
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.body !== void 0) scanString(op.body, targetName);
        if (op.setValue !== void 0) scanString(op.setValue, targetName);
      });
    }
    return findings;
  }
};
var NUMERIC_SUBSCRIPT = {
  id: "numeric-subscript",
  severity: "warning",
  description: "A `${VAR.N}` substitution ref uses a numeric segment (e.g. `${ARR.0}` or `${LATEST.items.0}`). Numeric subscripts are not a first-class language feature \u2014 `foreach IT in ${VAR}` is the canonical iteration pattern.",
  remediation: "Replace with `foreach IT in ${VAR}:` to iterate, or with `$set FIRST = ${VAR|first}` (when first-only is the intent). If a specific JSON-array element is unavoidable, bind it via an intermediary `$ json_parse` op + dotted descent against the parsed structure.",
  check: (ctx) => {
    const findings = [];
    const reported = /* @__PURE__ */ new Set();
    const re = /\$\{([A-Za-z_]\w*(?:\.\w+)+)/g;
    const scanString = (s, targetName) => {
      let m;
      while ((m = re.exec(s)) !== null) {
        const ref = m[1];
        const segments = ref.split(".");
        const hasNumeric = segments.slice(1).some((seg) => /^\d+$/.test(seg));
        if (!hasNumeric) continue;
        const key = `${targetName}:${ref}`;
        if (reported.has(key)) continue;
        reported.add(key);
        findings.push({
          rule: "numeric-subscript",
          severity: "warning",
          message: `Substitution ref \`\${${ref}}\` in target '${targetName}' uses a numeric segment. Numeric subscripts aren't first-class; use \`foreach\` iteration or bind via \`$ json_parse\` for indexed access against parsed JSON.`,
          block: targetName,
          extras: { ref }
        });
      }
    };
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.body !== void 0) scanString(op.body, targetName);
        if (op.setValue !== void 0) scanString(op.setValue, targetName);
      });
    }
    return findings;
  }
};
var DEPRECATED_ADDRESSED_TO = {
  id: "deprecated-addressed-to",
  severity: "warning",
  description: "`$ data_write addressed_to=...` is not the canonical kwarg for the bundled DataStoreMcpConnector. The bundled bridge reads `recipients=[...]` (array). `addressed_to` may parse but silently drops in default deployments.",
  remediation: 'Rewrite as `$ data_write content="..." recipients=[<agent_id>, ...] -> R`. The bracket-array form is the canonical shape that the bundled `DataStoreMcpConnector` reads. Adopters with a custom memory bridge that genuinely accepts `addressed_to` can wire it; this lint is a nudge toward the default contract.',
  check: (ctx) => {
    const findings = [];
    const reported = /* @__PURE__ */ new Set();
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.kind !== "$") return;
        const m = /^([A-Za-z_][\w:-]*)/.exec(op.body);
        if (m === null) return;
        const toolName = m[1];
        if (toolName !== "data_write") return;
        if (!/\baddressed_to\s*=/.test(op.body)) return;
        const key = `${targetName}:${op.body}`;
        if (reported.has(key)) return;
        reported.add(key);
        findings.push({
          rule: "deprecated-addressed-to",
          severity: "warning",
          message: `\`$ data_write ... addressed_to=...\` in target '${targetName}' \u2014 the bundled DataStoreMcpConnector reads \`recipients=[...]\`, not \`addressed_to=\`. Use \`recipients=[<agent_id>, ...]\` (bracket-array form).`,
          block: targetName
        });
      });
    }
    return findings;
  }
};
var LEGACY_FRONTMATTER_HEADER = {
  id: "legacy-frontmatter-header",
  severity: "warning",
  description: "A frontmatter header was renamed in a previous version; the legacy name is silently ignored at runtime. Migrate to the current name.",
  remediation: "Rename the header per the message. The parser silently drops unknown headers, so this advisory is the only signal that the field isn't reaching its destination.",
  check: (ctx) => {
    const findings = [];
    const lines = ctx.source.split("\n");
    for (let i = 0; i < lines.length; i++) {
      const line = lines[i];
      if (/^#\s*Delivery-context:/i.test(line)) {
        findings.push({
          rule: "legacy-frontmatter-header",
          severity: "warning",
          message: "Header `# Delivery-context:` was renamed to `# Event-type:` in v0.9.6. The legacy header is silently ignored at runtime \u2014 migrate to `# Event-type:` so the value flows to `meta.event_type` on delivery.",
          extras: { legacy_header: "# Delivery-context:", new_header: "# Event-type:", line: i + 1 }
        });
      }
    }
    return findings;
  }
};
var OUTPUT_AGENT_TARGET_NO_CONNECTOR = {
  id: "output-agent-target-no-connector",
  severity: "warning",
  description: "`# Output: agent: <name>` or `# Output: template: <name>` declared but no `AgentConnector` is wired; delivery silently no-ops via the NoOp default.",
  remediation: "Wire an AgentConnector implementation in your bootstrap (`registry.registerAgentConnector(name, instance)`). See `docs/adopter-playbook.md` for the contract.",
  check: (ctx) => {
    if (ctx.agentConnectorNames === void 0) return [];
    if (ctx.agentConnectorNames.length > 0) return [];
    const findings = [];
    const agentBoundOutputs = ctx.parsed.outputs.filter(
      (o) => (o.kind === "agent" || o.kind === "template") && o.target !== void 0
    );
    for (const decl of agentBoundOutputs) {
      findings.push({
        rule: "output-agent-target-no-connector",
        severity: "warning",
        message: `\`# Output: ${decl.kind}: ${decl.target}\` declared but no AgentConnector is wired; delivery silently no-ops via the NoOp default.`
      });
    }
    return findings;
  }
};
function isAncestorScope(initPath, appendPath) {
  if (initPath.length >= appendPath.length) return false;
  for (let i = 0; i < initPath.length; i++) {
    if (initPath[i].id !== appendPath[i].id) return false;
  }
  return true;
}
function isSameScope(a, b) {
  if (a.length !== b.length) return false;
  for (let i = 0; i < a.length; i++) if (a[i].id !== b[i].id) return false;
  return true;
}
function pathContainsForeach(p) {
  for (const n of p) if (n.kind === "foreach") return true;
  return false;
}
function walkOpsWithScope(ops, visit, nextScopeId, path = []) {
  for (const op of ops) {
    visit(op, path);
    if (op.foreachBody !== void 0) {
      const child = { id: nextScopeId.n++, kind: "foreach" };
      walkOpsWithScope(op.foreachBody, visit, nextScopeId, [...path, child]);
    }
    if (op.ifBranches !== void 0) {
      for (const b of op.ifBranches) {
        const child = { id: nextScopeId.n++, kind: "if-branch" };
        walkOpsWithScope(b.body, visit, nextScopeId, [...path, child]);
      }
    }
    if (op.ifElseBody !== void 0) {
      const child = { id: nextScopeId.n++, kind: "if-else" };
      walkOpsWithScope(op.ifElseBody, visit, nextScopeId, [...path, child]);
    }
  }
}
function isStaticListLiteral(raw) {
  const t = raw.trim();
  return t.startsWith("[") && t.endsWith("]");
}
function isNumericBooleanOrNullLiteral(raw) {
  const t = raw.trim();
  if (t === "true" || t === "false" || t === "null") return true;
  if (/^-?\d+$/.test(t) || /^-?\d+\.\d+$/.test(t)) return true;
  if (t.startsWith("{") && t.endsWith("}")) return true;
  return false;
}
var UNGUARDED_DOTTED_REF_IN_CONDITION = {
  id: "unguarded-dotted-ref-in-condition",
  severity: "warning",
  description: "A dotted reference (`$(X.field)`) used as an `if` condition operand without a `|fallback:` guard. As of v0.40.0 an unresolved condition operand raises instead of evaluating false.",
  // The line breaks are load-bearing (ruled `c0b8e814`). This message presents
  // TWO valid outcomes and "leave it raising" has to read as first-class. Run
  // flat, it reads as one recommendation with a qualification — and since
  // "no change is needed" is not actionable text while `|fallback:"true"` is,
  // a reader scanning for what to DO finds only the token we do not want taken
  // by default. Keep the fork visible.
  remediation: 'Check first: should this reference always resolve?\n\n  \u2022 If the field is always present in a well-formed response, this warning is\n    EXPECTED and NO CHANGE IS NEEDED \u2014 raising is the behaviour you want, because\n    absence would mean something upstream is broken.\n\n  \u2022 Only if absence is a normal, expected state at this site, say so explicitly:\n        truthy       $(X.field|fallback:"true")\n        comparison   $(X.field|fallback:"none") != "none"\n\n  A fallback suppresses the raise. Do not add one to quiet this warning.',
  check: (ctx) => {
    const findings = [];
    const OPERAND = /\$[({]([A-Za-z_]\w*(?:\.[A-Za-z_]\w*)+)((?:\s*\|\s*[A-Za-z_]\w*(?:\s*:\s*"[^"]*")?)*)[)}]/g;
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.ifBranches === void 0) return;
        for (const b of op.ifBranches) {
          const scanned = b.cond.replace(/:\s*"[^"]*"/g, ':""');
          for (const m of scanned.matchAll(OPERAND)) {
            const ref = m[1];
            const chain = m[2] ?? "";
            if (/\|\s*fallback\s*:/.test(chain)) continue;
            const negated = /(^|\s)not\s/.test(b.cond);
            const inequality = /!=/.test(b.cond);
            const fires = negated !== inequality;
            findings.push({
              rule: "unguarded-dotted-ref-in-condition",
              severity: "warning",
              message: `In target '${targetName}': \`$(${ref})\` is a dotted reference in an \`if\` condition. As of v0.40.0, a condition operand that cannot be resolved RAISES instead of evaluating false. Absence here would ${fires ? "FIRE" : "SKIP"} this branch.`,
              block: targetName
            });
          }
        }
      });
    }
    return findings;
  }
};
var UNINITIALIZED_APPEND = {
  id: "uninitialized-append",
  severity: "error",
  description: "`$append VAR ...` where VAR isn't initialized in any enclosing scope (target body, # Vars: declaration, or shallower foreach/if block).",
  remediation: "Add `$set VAR = []` before the `$append` (in the target body, not inside the foreach), or declare in `# Vars: VAR=[]`. If you meant a different variable, check the spelling against your declarations.",
  check: (ctx) => {
    const declaredGlobal = /* @__PURE__ */ new Set();
    for (const v of ctx.parsed.vars) declaredGlobal.add(v.name);
    for (const r of ctx.parsed.requires) declaredGlobal.add(r.target);
    const findings = [];
    for (const [targetName, target] of ctx.parsed.targets) {
      const inits = /* @__PURE__ */ new Map();
      const sc1 = { n: 1 };
      walkOpsWithScope(target.ops, (op, path) => {
        if (op.kind === "$set" && op.setName !== void 0) {
          const arr = inits.get(op.setName) ?? [];
          arr.push([...path]);
          inits.set(op.setName, arr);
        }
      }, sc1);
      const sc2 = { n: 1 };
      walkOpsWithScope(target.ops, (op, path) => {
        if (op.kind !== "$append" || op.setName === void 0) return;
        const varName = op.setName;
        if (declaredGlobal.has(varName)) return;
        const initPaths = inits.get(varName) ?? [];
        const hasAncestor = initPaths.some((ip) => isAncestorScope(ip, path));
        const hasSame = initPaths.some((ip) => isSameScope(ip, path));
        const isVisible = hasAncestor || hasSame;
        const hasOther = initPaths.some((ip) => !isAncestorScope(ip, path) && !isSameScope(ip, path));
        if (initPaths.length === 0) {
          findings.push({
            rule: "uninitialized-append",
            severity: "error",
            message: `\`$append ${varName} ...\` in target '${targetName}': ${varName} is not initialized. Add \`$set ${varName} = []\` before the \`$append\` (or declare in \`# Vars: ${varName}=[]\`). If you meant a different variable, check the spelling against your declarations.`,
            block: targetName,
            extras: { var_name: varName }
          });
        } else if (!isVisible && hasOther) {
          findings.push({
            rule: "uninitialized-append",
            severity: "error",
            message: `\`$append ${varName} ...\` in target '${targetName}': ${varName}'s \`$set\` initialization is in a sibling or inner block, not visible at this append site. Move the init to the target body (or a common enclosing scope) before the \`$append\`.`,
            block: targetName,
            extras: { var_name: varName }
          });
        }
      }, sc2);
    }
    return findings;
  }
};
var FOREACH_LOCAL_ACCUMULATOR_TARGET = {
  id: "foreach-local-accumulator-target",
  severity: "error",
  description: "`$append VAR ...` where VAR's `$set VAR = []` initialization is in the SAME scope (typically same foreach body). Each iteration resets VAR; the accumulator silently loses all but the last iteration's append.",
  remediation: "Move `$set VAR = []` outside the foreach (to the target body), so the append mutates a single outer-scope list that persists across iterations.",
  check: (ctx) => {
    const findings = [];
    for (const [targetName, target] of ctx.parsed.targets) {
      const inits = /* @__PURE__ */ new Map();
      const sc1 = { n: 1 };
      walkOpsWithScope(target.ops, (op, path) => {
        if (op.kind === "$set" && op.setName !== void 0) {
          const arr = inits.get(op.setName) ?? [];
          arr.push([...path]);
          inits.set(op.setName, arr);
        }
      }, sc1);
      const sc2 = { n: 1 };
      walkOpsWithScope(target.ops, (op, path) => {
        if (op.kind !== "$append" || op.setName === void 0) return;
        const initPaths = inits.get(op.setName) ?? [];
        const hasAncestor = initPaths.some((ip) => isAncestorScope(ip, path));
        const hasSame = initPaths.some((ip) => isSameScope(ip, path));
        if (!hasAncestor && hasSame && pathContainsForeach(path)) {
          findings.push({
            rule: "foreach-local-accumulator-target",
            severity: "error",
            message: `\`$append ${op.setName} ...\` in target '${targetName}': \`$set ${op.setName} = []\` is in the same scope as the append (typically the same foreach body). Each iteration resets ${op.setName}, silently losing all but the last iteration's data. Move the \`$set ${op.setName} = []\` to the target body, before the foreach.`,
            block: targetName,
            extras: { var_name: op.setName }
          });
        }
      }, sc2);
    }
    return findings;
  }
};
var APPEND_TO_NON_LIST = {
  id: "append-to-non-list",
  severity: "error",
  description: "`$append VAR ...` where VAR's static initialization is a numeric, boolean, null, or object literal. $append v0.5.0 permits list (push) and string (concat) targets only.",
  remediation: 'Initialize VAR with a list literal (`$set VAR = []` for list-append) or a string literal (`$set VAR = ""` for string-concat). Numeric/boolean/null/object targets don\'t compose with `$append`.',
  check: (ctx) => {
    const staticInits = /* @__PURE__ */ new Map();
    for (const v of ctx.parsed.vars) {
      if (v.default !== void 0) staticInits.set(v.name, v.default);
    }
    const findings = [];
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.kind === "$set" && op.setName !== void 0 && op.setValue !== void 0 && !/\$[(\{]/.test(op.setValue)) {
          staticInits.set(op.setName, op.setValue);
        }
      });
      walkOps(target.ops, (op) => {
        if (op.kind !== "$append" || op.setName === void 0) return;
        const init = staticInits.get(op.setName);
        if (init === void 0) return;
        if (isStaticListLiteral(init)) return;
        if (!isNumericBooleanOrNullLiteral(init)) return;
        findings.push({
          rule: "append-to-non-list",
          severity: "error",
          message: `\`$append ${op.setName} ...\` in target '${targetName}': ${op.setName} is initialized to a non-list, non-string value (\`${init.slice(0, 40)}${init.length > 40 ? "..." : ""}\`). $append requires a list-typed or string-typed target.`,
          block: targetName,
          extras: { var_name: op.setName, init_value: init }
        });
      });
    }
    return findings;
  }
};
var APPEND_STRUCTURED_TO_STRING = {
  id: "append-structured-to-string",
  severity: "info",
  description: "`$append VAR ${REF}` where VAR is a string accumulator and ${REF} is a bare `$` op output (possibly a structured list/object) with no `.field` accessor and no `|json` filter. Appending a structured value to a string stringifies and fragments it.",
  remediation: "If ${REF} is a structured value, project a scalar field (`${REF.detail}`) or serialize it explicitly (`${REF|json}`). Unsure of the shape? `runtime_capabilities({tool: \"<connector>.<tool>\"})` reports the tool's `observed_output_shape` from prior runs. If ${REF} is already a scalar string, this advisory doesn't apply.",
  check: (ctx) => {
    const findings = [];
    const origins = buildBindingOrigins(ctx.parsed);
    const bareRefFull = /^\s*\$(?:\(([^)]*)\)|\{([^}]*)\})\s*$/;
    for (const [targetName, target] of ctx.parsed.targets) {
      const staticInits = /* @__PURE__ */ new Map();
      for (const v of ctx.parsed.vars) {
        if (v.default !== void 0) staticInits.set(v.name, v.default);
      }
      walkOps(target.ops, (op) => {
        if (op.kind === "$set" && op.setName !== void 0 && op.setValue !== void 0 && !/\$[(\{]/.test(op.setValue)) {
          staticInits.set(op.setName, op.setValue);
        }
      });
      walkOps(target.ops, (op) => {
        if (op.kind !== "$append" || op.setName === void 0 || op.setValue === void 0) return;
        const init = staticInits.get(op.setName);
        if (init === void 0) return;
        if (isStaticListLiteral(init)) return;
        if (isNumericBooleanOrNullLiteral(init)) return;
        const m = bareRefFull.exec(op.setValue);
        if (m === null) return;
        const interior = m[1] ?? m[2];
        const beforeFilter = interior.split("|")[0];
        const filterChain = interior.slice(beforeFilter.length);
        if (beforeFilter.includes(".")) return;
        if (/\bjson\b/.test(filterChain)) return;
        const rootVar = beforeFilter.trim();
        const origin = origins.get(rootVar);
        if (origin === void 0 || origin.kind !== "op-output" || origin.op !== "$") return;
        findings.push({
          rule: "append-structured-to-string",
          severity: "info",
          message: `In target '${targetName}': \`$append ${op.setName} \${${interior}}\` appends a bare \`$\` op output to string accumulator \`${op.setName}\`. If \${${interior}} is a structured value (list/object \u2014 e.g. an array of records), string-appending it stringifies and fragments it (the array comma-splits into a mangled blob). Project a field \u2014 \`\${${rootVar}.detail}\` \u2014 or serialize explicitly \u2014 \`\${${rootVar}|json}\`. If it's already a scalar string, ignore this.`,
          block: targetName,
          extras: { var_name: op.setName, ref: interior, ...origin.toolName !== void 0 ? { tool_name: origin.toolName } : {} }
        });
      });
    }
    return findings;
  }
};
function buildBindingOrigins(parsed) {
  const origins = /* @__PURE__ */ new Map();
  for (const v of parsed.vars) {
    origins.set(v.name, { kind: "vars", ...v.default !== void 0 ? { rawDefault: v.default } : {} });
  }
  for (const [, target] of parsed.targets) {
    walkOps(target.ops, (op) => {
      if (op.kind === "$set" && op.setName !== void 0 && op.setValue !== void 0) {
        if (/\$[(\{]/.test(op.setValue)) {
          origins.set(op.setName, { kind: "set-ref" });
        } else {
          origins.set(op.setName, { kind: "set-literal", value: op.setValue });
        }
      }
      if (op.outputVar !== void 0) {
        if (op.kind === "$") {
          const m = /^([A-Za-z_][\w:-]*)/.exec(op.body);
          const toolName = m !== null ? m[1] : void 0;
          origins.set(op.outputVar, { kind: "op-output", op: "$", ...toolName !== void 0 ? { toolName } : {} });
        } else if (op.kind === "shell") {
          origins.set(op.outputVar, { kind: "op-output", op: "shell" });
        }
      }
      if (op.kind === "foreach" && op.foreachIter !== void 0) {
        origins.set(op.foreachIter, { kind: "foreach-iter" });
      }
    });
  }
  return origins;
}
function isOriginSuspect(origin) {
  if (origin === void 0) return false;
  switch (origin.kind) {
    case "vars":
      if (origin.rawDefault === void 0) return false;
      return /\s/.test(origin.rawDefault);
    case "set-literal":
      return /\s/.test(origin.value);
    case "set-ref":
      return true;
    // RHS contains a ref — value shape unknown, treat as suspect
    case "op-output":
      return true;
    // tool/model/retrieval outputs are always suspect
    case "foreach-iter":
      return true;
  }
}
var UNQUOTED_SUBSTITUTION_IN_KWARG_VALUE = {
  id: "unquoted-substitution-in-kwarg-value",
  severity: "warning",
  description: 'A `shell(command="... $(VAR) ...")` op has an unquoted `$(VAR)` / `${VAR}` substitution where VAR may resolve to a value containing whitespace. The shell body is whitespace-tokenized before the spawn, so only the first chunk binds \u2014 silent word-splitting. (The `$` MCP-dispatch path was retired in v0.39.2 (ticket 7ca043f9): `$` kwargs are now parsed BEFORE substitution, so an unquoted `${VAR}` binds the whole value regardless of whitespace or embedded quotes \u2014 quoting is no longer needed there for correctness.)',
  remediation: 'Wrap the shell substitution in quotes: `"$(VAR)"`. The tokenizer respects quoted regions, preventing the word-split. (For `$` dispatch this is no longer required \u2014 as of v0.39.2 the value binds whole either way; quote only to force a value to string type instead of coercing `5`/`true`.)',
  check: (ctx) => {
    const findings = [];
    const origins = buildBindingOrigins(ctx.parsed);
    const reported = /* @__PURE__ */ new Set();
    const subStPattern = /\$(?:\(([^|)\s]+)|\{([^|}\s]+))/;
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.kind === "shell") {
          const tokens = tokenizeKeywordArgs(op.body);
          for (const tok of tokens) {
            if (tok.startsWith('"') && tok.endsWith('"') || tok.startsWith("'") && tok.endsWith("'")) continue;
            if (!(tok.startsWith("$(") || tok.startsWith("${"))) continue;
            const m = subStPattern.exec(tok);
            if (m === null) continue;
            const varName = m[1] ?? m[2];
            const rootVar = varName.split(".")[0];
            const origin = origins.get(rootVar);
            if (!isOriginSuspect(origin)) continue;
            const dedupKey = `${targetName}:shell:${varName}`;
            if (reported.has(dedupKey)) continue;
            reported.add(dedupKey);
            findings.push({
              rule: "unquoted-substitution-in-kwarg-value",
              severity: "warning",
              message: `\`shell(command="... \${${varName}} ...")\` in target '${targetName}': unquoted substitution. ${describeOriginRisk(origin)} Wrap as \`"\${${varName}}"\` to prevent silent word-splitting if the value contains whitespace.`,
              block: targetName,
              extras: { var_name: varName, origin: origin.kind, op: "shell" }
            });
          }
        }
      });
    }
    return findings;
  }
};
function describeOriginRisk(origin) {
  switch (origin.kind) {
    case "vars":
      return `\`# Vars:\` default for this variable contains whitespace.`;
    case "set-literal":
      return `\`$set\` literal value contains whitespace.`;
    case "set-ref":
      return `\`$set\` RHS contains a \`$(REF)\` substitution \u2014 resolved value shape is unknown statically.`;
    case "op-output":
      return `Variable is bound from a \`${origin.op}\` op output \u2014 tool/model results may contain whitespace.`;
    case "foreach-iter":
      return `Variable is a \`foreach\` iterator \u2014 element type unknown statically.`;
  }
}
var DEPRECATED_SUBSTITUTION_SHAPE = {
  id: "deprecated-substitution-shape",
  severity: "warning",
  description: "A `$(VAR)` substitution uses the legacy v0.6.x form deprecated in v0.7.0.",
  remediation: "Rewrite to `${VAR}` canonical form. Both forms produce identical results during the v0.7.x grace period; tier-1 promotion lands in v0.8/v0.9. The `$$(VAR)` escape (for `@ unsafe` shell literal pass-through) is unchanged.",
  check: (ctx) => {
    const findings = [];
    const legacyRe = /(?<!\$)\$\(([^|)\s]+)/g;
    for (const [targetName, target] of ctx.parsed.targets) {
      const reported = /* @__PURE__ */ new Set();
      const scanOp = (op, scope) => {
        const text = collectOpText(op);
        let m;
        while ((m = legacyRe.exec(text)) !== null) {
          const varName = m[1];
          const key = `${targetName}:${scope}:${varName}`;
          if (reported.has(key)) continue;
          reported.add(key);
          findings.push({
            rule: "deprecated-substitution-shape",
            severity: "warning",
            message: `Substitution '$(${varName})' in target '${targetName}'${scope === "else" ? " (else block)" : ""} uses the legacy v0.6.x form. Rewrite as '\${${varName}}'.`,
            block: targetName,
            extras: { var_name: varName, legacy_form: `$(${varName})`, canonical_form: `\${${varName}}` }
          });
        }
        legacyRe.lastIndex = 0;
      };
      walkOps(target.ops, (op) => scanOp(op, "main"));
      if (target.elseBlock !== void 0) {
        walkOps(target.elseBlock, (op) => scanOp(op, "else"));
      }
    }
    return findings;
  }
};
var OBJECT_ITERATION_ADVISORY = {
  id: "object-iteration-advisory",
  severity: "info",
  description: "A `foreach IT in ${VAR}` iterates a bound variable whose origin is a `$` MCP tool output, without a `.field` accessor. The tool may return a bare array OR an envelope-wrapped one \u2014 verify against the tool's actual response shape.",
  remediation: 'Verify the tool\'s response shape \u2014 `runtime_capabilities({tool: "<connector>.<tool>"})` reports its `observed_output_shape` (recorded from prior runs), so you can see the actual envelope before committing field access. Some MCP tools return bare arrays (iterate directly: `foreach IT in ${VAR}` is correct); others wrap arrays in envelopes (e.g., `.items`, `.results`, `.data`) and need `foreach IT in ${VAR.items}` or the actual field. If your tool is known to return bare arrays, configure `LintOptions.bareArrayReturnTools` to suppress this advisory.',
  check: (ctx) => {
    const findings = [];
    const origins = buildBindingOrigins(ctx.parsed);
    const suppressedTools = new Set(ctx.bareArrayReturnTools);
    const bareRef = /^\s*\$(?:\(([A-Za-z_]\w*)\)|\{([A-Za-z_]\w*)\})\s*$/;
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.kind !== "foreach" || op.foreachList === void 0) return;
        const m = bareRef.exec(op.foreachList);
        if (m === null) return;
        const varName = m[1] ?? m[2];
        const origin = origins.get(varName);
        if (origin === void 0) return;
        if (origin.kind !== "op-output" || origin.op !== "$") return;
        if (origin.toolName !== void 0 && suppressedTools.has(origin.toolName)) return;
        findings.push({
          rule: "object-iteration-advisory",
          severity: "info",
          message: `In target '${targetName}': \`foreach ${op.foreachIter} in \${${varName}}\` iterates a bare \`$\` op output without a \`.field\` accessor. The tool may return a bare array (in which case bare iteration is correct) OR an envelope shape (e.g., \`{items: [...]}\`) which needs \`foreach ${op.foreachIter} in \${${varName}.items}\`. Verify against the tool's actual response.`,
          block: targetName,
          extras: { var_name: varName, foreach_iter: op.foreachIter, ...origin.toolName !== void 0 ? { tool_name: origin.toolName } : {} }
        });
      });
    }
    return findings;
  }
};
var ADDRESS_ROUTED_WAKE_INFO = {
  id: "address-routed-wake",
  severity: "info",
  description: 'A `notify(agent="X@session")` op or `# Output: agent: X@session` decl uses the address-routed wake-class form \u2014 the runtime routes to AgentConnector.wake() rather than deliver().',
  remediation: "This is informational, not an error. The `@session` suffix on the address is the wake signal (v0.18.5 \u2014 Perry thread c453afa2). To target a bare identity (mailbox-class deliver), drop the `@session` suffix; to target a specific live session (wake-class interrupt), keep it. Same rule across notify() + lifecycle hooks.",
  check: (ctx) => {
    const findings = [];
    for (const [targetName, target] of ctx.parsed.targets) {
      walkOps(target.ops, (op) => {
        if (op.kind !== "notify" || op.notifyParams === void 0) return;
        const addr = op.notifyParams.agent;
        if (!addr.includes("@")) return;
        findings.push({
          rule: "address-routed-wake",
          severity: "info",
          message: `In target '${targetName}': \`notify(agent="${addr}")\` \u2014 the \`@session\` suffix routes this to AgentConnector.wake() (wake-class interrupt), not deliver(). Substrate sees the opaque composite agent_id; this is the canonical way to wake a specific live session.`,
          block: targetName,
          extras: { agent: addr, surface: "notify" }
        });
      });
    }
    for (const decl of ctx.parsed.outputs) {
      if (decl.kind !== "agent" && decl.kind !== "template") continue;
      const addr = decl.target;
      if (addr === void 0 || !addr.includes("@")) continue;
      findings.push({
        rule: "address-routed-wake",
        severity: "info",
        message: `\`# Output: ${decl.kind}: ${addr}\` \u2014 the \`@session\` suffix routes this lifecycle-hook dispatch to AgentConnector.wake() (wake-class interrupt), not deliver(). Substrate sees the opaque composite agent_id.`,
        block: "(frontmatter)",
        extras: { agent: addr, surface: `output-${decl.kind}` }
      });
    }
    return findings;
  }
};
var UNBOUNDED_NO_DEADLINE = {
  id: "unbounded-no-deadline",
  severity: "info",
  description: "A skill has an external/effectful dispatch (`$` / `shell` / `notify`) with no per-op `timeout=`, no `# Timeout:`, and no `# Deadline:` \u2014 the leg can hang unboundedly.",
  remediation: "Bound each external leg with a per-op `timeout=N` (seconds) + a `(fallback: ...)` to degrade gracefully \u2014 the catchable, partial-tolerant lever (a timed-out leg throws a catchable error, so the rest of the run continues). `# Timeout: N` sets a per-op default for every op in the skill. `# Deadline: N` is a *different* tool: a whole-run UNCATCHABLE cap that aborts every leg including healthy ones when it trips \u2014 use it only for a hard total ceiling, never as the per-leg bound for a partial-tolerant gather.",
  check: (ctx) => {
    if (ctx.parsed.deadline !== null || ctx.parsed.timeout !== null) return [];
    let firstUnbounded;
    for (const [targetName, target] of ctx.parsed.targets) {
      const collect = (op) => {
        if (firstUnbounded !== void 0) return;
        if (op.kind === "$" || op.kind === "shell" || op.kind === "notify") {
          const legBounded = op.kind === "$" && /(?:^|\s)timeout\s*=/.test(op.body);
          if (!legBounded) firstUnbounded = targetName;
        }
      };
      walkOps(target.ops, collect);
      if (target.elseBlock !== void 0) walkOps(target.elseBlock, collect);
    }
    if (firstUnbounded === void 0) return [];
    return [{
      rule: "unbounded-no-deadline",
      severity: "info",
      message: `Unbounded external/effectful dispatch (target '${firstUnbounded}') \u2014 no per-op \`timeout=\`, no \`# Timeout:\`, no \`# Deadline:\`. Bound the leg with \`timeout=N\` + \`(fallback:)\` (catchable, partial-tolerant); reserve \`# Deadline:\` for a hard whole-run cap \u2014 it's uncatchable and aborts healthy legs too.`,
      block: firstUnbounded
    }];
  }
};
var RULES = [
  // Tier-1 (error)
  PARSE_ERROR,
  NO_TARGETS,
  NO_ENTRY_TARGET,
  ORPHAN_TARGET,
  UNKNOWN_CAPABILITY,
  UNDECLARED_VAR,
  UNKNOWN_RETURNS_REF,
  UNKNOWN_FILTER,
  UNSET_TEMPLATE_VAR,
  MALFORMED_OP_GRAMMAR,
  INVALID_CONDITIONAL_SYNTAX,
  SINGLE_EQUALS,
  INDENTATION,
  RESERVED_KEYWORD,
  UNKNOWN_SKILL_REFERENCE,
  UNKNOWN_TEMPLATE_REFERENCE,
  UNKNOWN_CONNECTOR,
  CONNECTOR_AS_TOOL,
  UNKNOWN_CONNECTOR_CLASS,
  UNWIRED_PRIMARY_CONNECTOR,
  DISALLOWED_TOOL,
  UNKNOWN_TOOL_ON_CONNECTOR,
  UNVERIFIED_QUALIFIED_TOOL,
  UNKNOWN_CONNECTOR_ARG,
  MISSING_REQUIRED_CONNECTOR_ARG,
  UNINITIALIZED_APPEND,
  UNGUARDED_DOTTED_REF_IN_CONDITION,
  FOREACH_LOCAL_ACCUMULATOR_TARGET,
  APPEND_TO_NON_LIST,
  DISABLED_SKILL_REFERENCE,
  CREDENTIAL_IN_ARGS,
  SECRET_USE_ONLY,
  SECRET_UNDECLARED,
  SECRET_DYNAMIC_NAME,
  STATUS_DISABLED,
  CIRCULAR_DEPENDENCY,
  MISSING_DEPENDENCY,
  MISSING_SKILLSTORE_FOR_DATA_REF,
  // Tier-2 (warning)
  DEPRECATED_QUESTION,
  SPACE_SEPARATED_VARS,
  UNKNOWN_FILE_ENCODING,
  DEPRECATED_SUBSTITUTION_SHAPE,
  UNSAFE_SHELL_AMBIGUOUS_SUBST,
  UNSAFE_SHELL_UNESCAPED_SUBST,
  SHELL_QUOTED_VAR_IN_COMMAND,
  UNSAFE_SHELL_OP,
  UNSAFE_SHELL_DISABLED,
  SHELL_BINARY_NOT_ALLOWED,
  UNCONFIRMED_MUTATION,
  UNQUOTED_SUBSTITUTION_IN_KWARG_VALUE,
  DRAFT_WITH_TRIGGER,
  REFERENCE_TO_DISABLED_SKILL,
  UNUSED_AUGMENTING_HEADER,
  OUTPUT_AGENT_TARGET_NO_EMIT,
  OUTPUT_AGENT_TARGET_NO_CONNECTOR,
  NUMERIC_SUBSCRIPT,
  DEPRECATED_ADDRESSED_TO,
  LEGACY_FRONTMATTER_HEADER,
  TRANSCRIPT_FOOTGUN,
  TEMPLATE_LOOKS_LIKE_TARGET,
  UNEXPORTED_FINAL_VAR_ACCESS,
  SET_JSON_LITERAL_ADVISORY,
  SKILL_NAME_COLLISION,
  UNKNOWN_LLM_MODEL,
  UNKNOWN_LLM_ARG,
  UNKNOWN_DATA_READ_ARG,
  // v0.9.2 — promoted from tier-3 info to tier-1 error (P0.9 in c9c667d2)
  NO_DEFAULT_TARGET,
  COLON_KWARG_SYNTAX,
  VARS_SPACE_SEPARATED,
  // Tier-3 (info)
  DUPLICATE_SKILL_NAME,
  PLUGIN_COLLISION,
  UNPARSED_JSON_FIELD_ACCESS,
  OBJECT_ITERATION_ADVISORY,
  APPEND_STRUCTURED_TO_STRING,
  ADDRESS_ROUTED_WAKE_INFO,
  BODY_TEMPLATE_DETECTED,
  EMIT_WITH_TEMPLATE,
  REMOTE_RESULT_NEEDS_PARSE,
  UNBOUNDED_NO_DEADLINE
];
function walkOps(ops, visit) {
  for (const op of ops) {
    visit(op);
    if (op.foreachBody !== void 0) walkOps(op.foreachBody, visit);
    if (op.ifBranches !== void 0) {
      for (const b of op.ifBranches) walkOps(b.body, visit);
    }
    if (op.ifElseBody !== void 0) walkOps(op.ifElseBody, visit);
  }
}
function collectAmpRefsFromOps(ops) {
  const out = [];
  const seen = /* @__PURE__ */ new Set();
  const emit = (name, via) => {
    const key = `${via}:${name}`;
    if (seen.has(key)) return;
    seen.add(key);
    out.push({ name, via });
  };
  walkOps(ops, (op) => {
    if (op.kind === "inline" && op.ampParams !== void 0) emit(op.ampParams.skillName, "inline");
    if (op.kind === "$" && /^execute_skill\b/.test(op.body)) {
      const m = /\b(?:skill_name|name)\s*=\s*(?:"([^"]+)"|'([^']+)'|([A-Za-z_][\w-]*))/.exec(op.body);
      if (m !== null) {
        const name = m[1] ?? m[2] ?? m[3];
        if (name !== void 0 && name !== "") emit(name, "$ execute_skill");
      }
    }
  });
  return out;
}
function extractVarRefs(op) {
  const text = collectOpText(op);
  const re = /\$(?:\(([^|)\s]+)((?:\s*\|\s*[A-Za-z_]\w*(?:\s*:\s*"[^"]*")?)*)\)|\{([^|}\s]+)((?:\s*\|\s*[A-Za-z_]\w*(?:\s*:\s*"[^"]*")?)*)\})/g;
  const refs = [];
  let m;
  while ((m = re.exec(text)) !== null) {
    const name = m[1] ?? m[3];
    const chain = m[2] ?? m[4] ?? "";
    if (/\|\s*fallback(?:\s*:|[\s|)])/.test(chain)) continue;
    refs.push(name);
  }
  return refs;
}
function extractVarRefsWithFilter(op) {
  const text = collectOpText(op);
  const re = /\$(?:\(([^|)\s]+)((?:\s*\|\s*[A-Za-z_]\w*(?:\s*:\s*"[^"]*")?)*)\)|\{([^|}\s]+)((?:\s*\|\s*[A-Za-z_]\w*(?:\s*:\s*"[^"]*")?)*)\})/g;
  const out = [];
  let m;
  while ((m = re.exec(text)) !== null) {
    const name = m[1] ?? m[3];
    const chain = m[2] ?? m[4] ?? "";
    if (!chain) {
      out.push({ name });
      continue;
    }
    const filterRe = /\|\s*([A-Za-z_]\w*)(?:\s*:\s*"[^"]*")?/g;
    let fm;
    while ((fm = filterRe.exec(chain)) !== null) {
      out.push({ name, filter: fm[1] });
    }
  }
  return out;
}
function collectOpText(op) {
  let text = op.body;
  if (op.setValue !== void 0) text += " " + op.setValue;
  if (op.foreachList !== void 0) text += " " + op.foreachList;
  if (op.argv !== void 0) text += " " + op.argv.join(" ");
  return text;
}
function collectClassesFromRegistry(registry) {
  if (registry === void 0) return null;
  return [
    ...registry.listSkillStoreClasses(),
    ...registry.listDataStoreClasses(),
    ...registry.listLocalModelClasses(),
    ...registry.listMcpConnectorClasses()
  ];
}
function collectMcpConnectorNamesFromRegistry(registry) {
  if (registry === void 0) return void 0;
  return registry.listMcpConnectors().map((e) => e.name);
}
function collectAgentConnectorNamesFromRegistry(registry) {
  if (registry === void 0) return void 0;
  return registry.listAgentConnectors().map((e) => e.name);
}
async function collectLocalModelInfoFromRegistry(registry) {
  if (registry === void 0) return void 0;
  const entries = registry.listLocalModels();
  const aliases = entries.map((e) => e.name);
  const available = /* @__PURE__ */ new Set();
  for (const entry of entries) {
    try {
      const m = await entry.instance.manifest();
      const inner = m.manifest;
      if (Array.isArray(inner.models_available)) {
        for (const tag of inner.models_available) available.add(tag);
      }
    } catch {
    }
  }
  return { aliases, modelsAvailable: [...available] };
}
function collectMcpConnectorAllowedToolsFromRegistry(registry) {
  const out = /* @__PURE__ */ new Map();
  if (registry === void 0) return out;
  for (const e of registry.listMcpConnectors()) {
    if (e.allowedTools !== void 0) out.set(e.name, e.allowedTools);
  }
  return out;
}
function collectMcpConnectorStaticToolsFromRegistry(registry) {
  const out = /* @__PURE__ */ new Map();
  if (registry === void 0) return out;
  for (const e of registry.listMcpConnectors()) {
    const ctor = e.ctor;
    if (ctor.staticTools !== void 0) {
      out.set(e.name, ctor.staticTools());
    } else {
      out.set(e.name, null);
    }
  }
  return out;
}
var CONNECTOR_SCHEMA_WARM_TIMEOUT_MS = 2e3;
async function collectMcpConnectorToolSchemasFromRegistry(registry) {
  const out = /* @__PURE__ */ new Map();
  if (registry === void 0) return out;
  await Promise.all(
    registry.listMcpConnectors().map(async (e) => {
      const instance = e.instance;
      if (typeof instance.describeTools !== "function") return;
      try {
        const descriptors = await Promise.race([
          instance.describeTools(),
          new Promise(
            (_, reject) => setTimeout(() => reject(new Error("describeTools timeout")), CONNECTOR_SCHEMA_WARM_TIMEOUT_MS)
          )
        ]);
        const allowed = e.allowedTools;
        const byTool = /* @__PURE__ */ new Map();
        for (const d of descriptors) {
          if (allowed !== void 0 && !allowed.includes(d.name)) continue;
          byTool.set(d.name, d);
        }
        out.set(e.name, byTool);
      } catch {
      }
    })
  );
  return out;
}
function buildFeatureSet(classes) {
  const provided = /* @__PURE__ */ new Set();
  for (const Ctor of classes) {
    const caps = Ctor.staticCapabilities();
    for (const [flag, value] of Object.entries(caps.features)) {
      if (value === true) provided.add(`${caps.connector_type}.${flag}`);
    }
  }
  return provided;
}

// upstream/src/skillcheck-ref.ts
function fail(msg) {
  process.stderr.write(`skillcheck: ${msg}
`);
  process.exit(2);
}
function buildStore(spec) {
  const skills = spec.skills ?? [];
  const meta = (s) => ({ name: s.name, version: "1", content_hash: "fixture", status: s.status });
  return {
    async metadata(name) {
      if (spec.error !== void 0) throw new Error(spec.error);
      const s = skills.find((k) => k.name === name);
      if (s === void 0) throw new SkillNotFoundError(name, "fixture");
      return meta(s);
    },
    async load(name) {
      if (spec.error !== void 0) throw new Error(spec.error);
      const s = skills.find((k) => k.name === name);
      if (s === void 0) throw new SkillNotFoundError(name, "fixture");
      return { name: s.name, version: "1", source: s.source };
    },
    async query() {
      return skills.map(meta);
    }
  };
}
async function main() {
  const args = process.argv.slice(2);
  let optionsPath;
  let skillPath;
  for (let i = 0; i < args.length; i++) {
    if (args[i] === "--options") {
      optionsPath = args[++i];
      if (optionsPath === void 0) fail("--options needs a file");
    } else if (skillPath === void 0) {
      skillPath = args[i];
    } else {
      fail("usage: skillcheck [--options OPTIONS.json] SKILL_FILE");
    }
  }
  if (skillPath === void 0) fail("usage: skillcheck [--options OPTIONS.json] SKILL_FILE");
  let source;
  try {
    source = readFileSync(skillPath, "utf8");
  } catch {
    fail(`cannot read ${skillPath}`);
  }
  let cli = {};
  if (optionsPath !== void 0) {
    try {
      cli = JSON.parse(readFileSync(optionsPath, "utf8"));
    } catch {
      fail(`cannot read options ${optionsPath}`);
    }
  }
  const opts = {};
  if (cli.callSite !== void 0) opts.callSite = cli.callSite;
  if (cli.enableUnsafeShell !== void 0) opts.enableUnsafeShell = cli.enableUnsafeShell;
  if (cli.mcpConnectorNames !== void 0) opts.mcpConnectorNames = cli.mcpConnectorNames;
  if (cli.mcpConnectorAllowedTools !== void 0) opts.mcpConnectorAllowedTools = new Map(Object.entries(cli.mcpConnectorAllowedTools));
  if (cli.mcpConnectorToolSchemas !== void 0) {
    opts.mcpConnectorToolSchemas = new Map(Object.entries(cli.mcpConnectorToolSchemas).map(([c, tools]) => [c, new Map(Object.entries(tools).map(([t, d]) => [t, { name: t, ...d }]))]));
  }
  if (cli.connectorConfigErrors !== void 0) opts.connectorConfigErrors = cli.connectorConfigErrors;
  if (cli.agentConnectorNames !== void 0) opts.agentConnectorNames = cli.agentConnectorNames;
  if (cli.localModelAliases !== void 0) opts.localModelAliases = cli.localModelAliases;
  if (cli.localModelsAvailable !== void 0) opts.localModelsAvailable = cli.localModelsAvailable;
  if (cli.bareArrayReturnTools !== void 0) opts.bareArrayReturnTools = cli.bareArrayReturnTools;
  if (cli.shellAllowlist !== void 0) opts.shellAllowlist = cli.shellAllowlist;
  if (cli.capabilities !== void 0) {
    opts.classes = cli.capabilities.map((caps) => ({ staticCapabilities: () => caps }));
  }
  if (cli.skillStore !== void 0) opts.skillStore = buildStore(cli.skillStore);
  const parsed = parse(source);
  const result = await lint(source, opts);
  const report = {
    parsed: { ...parsed, targets: Array.from(parsed.targets.values()) },
    lint: result
  };
  process.stdout.write(`${JSON.stringify(report, null, 2)}
`);
  process.exitCode = result.errorCount > 0 ? 1 : 0;
}
main().catch((err) => {
  process.stderr.write(`skillcheck: internal error: ${String(err)}
`);
  process.exit(3);
});
