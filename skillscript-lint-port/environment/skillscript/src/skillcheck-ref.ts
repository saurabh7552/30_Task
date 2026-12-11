// Reference CLI for the port task: parse + lint one skill file and print a
// JSON report. Wraps the upstream parser/linter unchanged.
import { readFileSync } from "node:fs";
import { parse } from "./parser.js";
import { lint, type LintOptions } from "./lint.js";
import { SkillNotFoundError } from "./errors.js";

interface FixtureSkill { name: string; status: "Draft" | "Approved" | "Disabled"; source: string }
interface CliOptions {
  callSite?: "cli" | "api" | "compile-preflight";
  enableUnsafeShell?: boolean;
  mcpConnectorNames?: string[];
  mcpConnectorAllowedTools?: Record<string, string[]>;
  mcpConnectorToolSchemas?: Record<string, Record<string, { inputSchema?: Record<string, unknown> }>>;
  connectorConfigErrors?: string[];
  agentConnectorNames?: string[];
  localModelAliases?: string[];
  localModelsAvailable?: string[];
  bareArrayReturnTools?: string[];
  shellAllowlist?: string[];
  capabilities?: Array<{ connector_type: string; features: Record<string, boolean> }>;
  skillStore?: { skills?: FixtureSkill[]; error?: string };
}

function fail(msg: string): never {
  process.stderr.write(`skillcheck: ${msg}\n`);
  process.exit(2);
}

function buildStore(spec: NonNullable<CliOptions["skillStore"]>): any {
  const skills = spec.skills ?? [];
  const meta = (s: FixtureSkill) => ({ name: s.name, version: "1", content_hash: "fixture", status: s.status });
  return {
    async metadata(name: string) {
      if (spec.error !== undefined) throw new Error(spec.error);
      const s = skills.find((k) => k.name === name);
      if (s === undefined) throw new SkillNotFoundError(name, "fixture");
      return meta(s);
    },
    async load(name: string) {
      if (spec.error !== undefined) throw new Error(spec.error);
      const s = skills.find((k) => k.name === name);
      if (s === undefined) throw new SkillNotFoundError(name, "fixture");
      return { name: s.name, version: "1", source: s.source };
    },
    async query() {
      return skills.map(meta);
    },
  };
}

async function main(): Promise<void> {
  const args = process.argv.slice(2);
  let optionsPath: string | undefined;
  let skillPath: string | undefined;
  for (let i = 0; i < args.length; i++) {
    if (args[i] === "--options") {
      optionsPath = args[++i];
      if (optionsPath === undefined) fail("--options needs a file");
    } else if (skillPath === undefined) {
      skillPath = args[i];
    } else {
      fail("usage: skillcheck [--options OPTIONS.json] SKILL_FILE");
    }
  }
  if (skillPath === undefined) fail("usage: skillcheck [--options OPTIONS.json] SKILL_FILE");
  let source: string;
  try { source = readFileSync(skillPath, "utf8"); } catch { fail(`cannot read ${skillPath}`); }
  let cli: CliOptions = {};
  if (optionsPath !== undefined) {
    try { cli = JSON.parse(readFileSync(optionsPath, "utf8")) as CliOptions; } catch { fail(`cannot read options ${optionsPath}`); }
  }
  const opts: LintOptions = {};
  if (cli.callSite !== undefined) opts.callSite = cli.callSite;
  if (cli.enableUnsafeShell !== undefined) opts.enableUnsafeShell = cli.enableUnsafeShell;
  if (cli.mcpConnectorNames !== undefined) opts.mcpConnectorNames = cli.mcpConnectorNames;
  if (cli.mcpConnectorAllowedTools !== undefined) opts.mcpConnectorAllowedTools = new Map(Object.entries(cli.mcpConnectorAllowedTools));
  if (cli.mcpConnectorToolSchemas !== undefined) {
    opts.mcpConnectorToolSchemas = new Map(Object.entries(cli.mcpConnectorToolSchemas).map(([c, tools]) =>
      [c, new Map(Object.entries(tools).map(([t, d]) => [t, { name: t, ...d } as any]))]));
  }
  if (cli.connectorConfigErrors !== undefined) opts.connectorConfigErrors = cli.connectorConfigErrors;
  if (cli.agentConnectorNames !== undefined) opts.agentConnectorNames = cli.agentConnectorNames;
  if (cli.localModelAliases !== undefined) opts.localModelAliases = cli.localModelAliases;
  if (cli.localModelsAvailable !== undefined) opts.localModelsAvailable = cli.localModelsAvailable;
  if (cli.bareArrayReturnTools !== undefined) opts.bareArrayReturnTools = cli.bareArrayReturnTools;
  if (cli.shellAllowlist !== undefined) opts.shellAllowlist = cli.shellAllowlist;
  if (cli.capabilities !== undefined) {
    opts.classes = cli.capabilities.map((caps) => ({ staticCapabilities: () => caps as any }));
  }
  if (cli.skillStore !== undefined) opts.skillStore = buildStore(cli.skillStore);

  const parsed = parse(source);
  const result = await lint(source, opts);
  const report = {
    parsed: { ...parsed, targets: Array.from(parsed.targets.values()) },
    lint: result,
  };
  process.stdout.write(`${JSON.stringify(report, null, 2)}\n`);
  process.exitCode = result.errorCount > 0 ? 1 : 0;
}

main().catch((err) => { process.stderr.write(`skillcheck: internal error: ${String(err)}\n`); process.exit(3); });
