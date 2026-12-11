#!/usr/bin/env python3
"""Generates the hidden scenario list (cases.json) for langchain-structured-agent.

Pure data generation: no langchain import. Expected observations are recorded afterwards by running
runner.py on the oracle tree (see mk_expected.sh). Every case carries a `cat` label; `kind` (new /
preserve) is decided later by comparing the oracle with the untouched checkout, and the labels are
used to check that the split matches the statements in instruction.md.
"""
import json
import sys

OUT = sys.argv[1] if len(sys.argv) > 1 else "cases.json"
cases = []


def add(case):
    cases.append(case)


# ------------------------------------------------------------------------------------ tools
def T(name, description, kind="tool", args=None, **kw):
    d = {"name": name, "description": description, "kind": kind}
    if args is not None:
        d["args"] = args
    d.update(kw)
    return d


PLAIN = T("search", "Look things up on the web")
PLAIN2 = T("calc", "Do arithmetic and return the number")
BR_DESC = T("fetch_json", 'Returns JSON like {"id": 1, "tags": ["a"]} for a URL')
BR_OPEN = T("opener", "Starts a block with { and never closes it")
BR_CLOSE = T("closer", "Ends with a stray }")
PLACE = T("templ", "Fills {name} and {0} and {} placeholders")
DOUBLE = T("dbl", "Literal {{double}} braces and }} stray and {{{quad}}}")
NAME_BR = T("get_{id}", "Tool whose name contains braces")
NAME_BR2 = T("lookup{}", "Another one, with {empty} braces in the description too")
PCT = T("fmt", "Mentions %s, %(x)s, $var and ${HOME} and \\n literally")

SINGLE_SETS = [
    [PLAIN], [BR_DESC], [BR_OPEN], [BR_CLOSE], [PLACE], [DOUBLE], [NAME_BR],
    [PLAIN, BR_DESC, NAME_BR], [BR_DESC, PLACE, PLAIN2], [NAME_BR2, DOUBLE], [PCT, BR_DESC],
]

S_LOOKUP = T("lookup", "Find records", "structured",
             [{"name": "query", "type": "str", "description": "What to look for"},
              {"name": "limit", "type": "int", "default": 10, "description": "Max rows"}])
S_TEMPL = T("render", "Render a template", "structured",
            [{"name": "template", "type": "str", "description": "A template like {user} said {msg}"},
             {"name": "strict", "type": "bool", "default": False}])
S_DEFAULT_DICT = T("configure", "Set options", "structured",
                   [{"name": "opts", "type": "dict", "default": {"a": 1, "b": {"c": [1, 2]}}},
                    {"name": "name", "type": "str"}])
S_DEFAULT_STR = T("emit", "Emit text", "structured",
                  [{"name": "text", "type": "str", "default": "{x}", "description": "text with {braces}"},
                   {"name": "other", "type": "str", "default": "}"}])
S_BOTH = T("both{1}", 'Description has {"k": "v"} too', "structured",
           [{"name": "payload", "type": "dict", "description": 'JSON such as {"a": [1, 2]}'},
            {"name": "mode", "type": "str", "default": "{{raw}}"}])
S_UNBAL = T("unbal", "Use } alone", "structured",
            [{"name": "x", "type": "str", "description": "opening { only"}])
S_LIST = T("many", "Takes a list", "structured",
           [{"name": "items", "type": "list", "description": "list of {id} values"},
            {"name": "count", "type": "float", "default": 1.5}])
STRUCT_SETS = [
    [S_LOOKUP], [S_TEMPL], [S_DEFAULT_DICT], [S_DEFAULT_STR], [S_BOTH], [S_UNBAL], [S_LIST],
    [S_LOOKUP, S_TEMPL, PLAIN], [S_BOTH, BR_DESC, S_DEFAULT_DICT], [S_LOOKUP, S_LIST],
]
SCHEMA1 = T("one_arg", "Single argument with a schema {x}", "tool_schema",
            [{"name": "q", "type": "str", "description": "query {like this}"}])

AGENT_NAMES = ["structured", "chat", "convo_chat", "zero_shot", "convo"]

# ------------------------------------------------------------------------------------ prompts
for ag in AGENT_NAMES:
    for i, ts in enumerate(SINGLE_SETS):
        add({"id": f"prompt.default.{ag}.{i}", "op": "prompt", "cat": "braces_tools", "agent": ag, "tools": ts})
    add({"id": f"prompt.schema1.{ag}", "op": "prompt", "cat": "braces_tools", "agent": ag, "tools": [SCHEMA1, PLAIN]})
    for i, ts in enumerate([[PLAIN], [PLAIN, PLAIN2], [S_LOOKUP]]):
        if ag != "structured" and ts[0] is S_LOOKUP:
            continue
        add({"id": f"prompt.plainbase.{ag}.{i}", "op": "prompt", "cat": "plain", "agent": ag, "tools": ts})
    for i, ts in enumerate([[PLAIN, BR_DESC], [NAME_BR2]]):
        add({"id": f"prompt.init.{ag}.{i}", "op": "prompt", "cat": "braces_tools", "agent": ag, "tools": ts,
             "via": "initialize_agent"})

for i, ts in enumerate(STRUCT_SETS):
    add({"id": f"prompt.args.structured.{i}", "op": "prompt", "cat": "args_braces", "agent": "structured", "tools": ts})
    add({"id": f"prompt.args.structured.init.{i}", "op": "prompt", "cat": "args_braces", "agent": "structured",
         "tools": ts, "via": "initialize_agent"})
for i, ts in enumerate([[PLAIN], [PLAIN, PLAIN2], [SCHEMA1]]):
    add({"id": f"prompt.args.tool.{i}", "op": "prompt", "cat": "args_braces", "agent": "structured", "tools": ts})

# custom templates: the pieces the caller provides are still templates; only tool text is literal
CUSTOM = {
    "structured": [
        {"prefix": "You are helping {who}. Tools:", "suffix": "Answer for {who}. Begin! {input}"},
        {"format_instructions": 'Valid: {tool_names}\n```\n{{{{"action": $NAME, "action_input": $IN}}}}\n```'},
        {"human_message_template": "Q: {input}\n(scratch) {agent_scratchpad}\nWho: {who}"},
        {"input_variables": ["input", "agent_scratchpad", "who"], "prefix": "Hello {who}."},
        {"memory_prompts": [{"$placeholder": "chat_history"}]},
    ],
    "chat": [
        {"system_message_prefix": "Dear {who}, you may use:", "system_message_suffix": "Bye {who}"},
        {"format_instructions": 'Names: {tool_names}\n{{{{"action": 1}}}}'},
        {"human_message": "Ask: {input} / {agent_scratchpad} / {who}"},
        {"input_variables": ["input", "agent_scratchpad", "who"], "system_message_prefix": "Hi {who}"},
    ],
    "convo_chat": [
        {"system_message": "System for {{who}}"},
        {"human_message": "TOOLS:\n{{tools}}\n\n{format_instructions}\n\nAsk: {{{{input}}}}"},
    ],
    "zero_shot": [
        {"prefix": "Hi {who}, tools:", "suffix": "Q: {input} {agent_scratchpad} ({who})"},
        {"format_instructions": 'Pick [{tool_names}] and answer {{{{"a": 1}}}}'},
        {"input_variables": ["input", "agent_scratchpad", "who"], "prefix": "Hi {who}"},
    ],
    "convo": [
        {"prefix": "Hi {who}, the tools:", "suffix": "{chat_history}\n{input}\n{agent_scratchpad}\n{who}"},
        {"format_instructions": 'Use [{tool_names}] as {ai_prefix} to {human_prefix}: {{{{"x": 1}}}}'},
        {"ai_prefix": "Bot", "human_prefix": "Me"},
    ],
}
for ag, variants in CUSTOM.items():
    for i, kw in enumerate(variants):
        for j, ts in enumerate([[PLAIN, PLAIN2], [BR_DESC, NAME_BR, PLACE]]):
            inputs = {}
            if "who" in json.dumps(kw):
                inputs["who"] = "Ann"
            if "chat_history" in json.dumps(kw) and ag in ("structured",):
                inputs["chat_history"] = []
            add({"id": f"prompt.custom.{ag}.{i}.{j}", "op": "prompt", "cat": "custom" if j == 0 else "custom_braces",
                 "agent": ag, "tools": ts, "kwargs": kw, "inputs": inputs})

# ------------------------------------------------------------------------------------ parsing
A = '{"action": "search", "action_input": "weather in Paris"}'
AD = '{"action": "lookup", "action_input": {"query": "x", "limit": 3, "tags": ["a", "b"]}}'
A_NOIN = '{"action": "noop"}'
F = '{"action": "Final Answer", "action_input": "It is sunny."}'
F_FENCE = '{"action": "Final Answer", "action_input": "Run this:\\n```python\\nprint(1)\\n```\\nDone."}'
F_FENCE2 = ('{"action": "Final Answer", "action_input": "```bash\\nls -la\\n```\\nand also ```inline``` text"}')
F_BRACES = '{"action": "Final Answer", "action_input": "Use {x} and {{y}} ok"}'
F_DICT = '{"action": "Final Answer", "action_input": {"answer": 4, "why": ["math"]}}'
NOACT = '{"data": [1, 2, 3], "note": "just a sample"}'
A2 = '{"action": "calc", "action_input": "2+2"}'

PARSERS = ["structured", "chat", "convo_chat", "json_agent", "react_json"]
N = 0


def padd(parser, label, cat, text):
    global N
    N += 1
    add({"id": f"parse.{parser}.{label}", "op": "parse", "cat": cat, "parser": parser, "text": text})


def fenced(body, tag="json", nl="\n", pre="Thought: I should check.\nAction:", post=""):
    return f"{pre}{nl}```{tag}{nl}{body}{nl}```{post}"


for p in PARSERS:
    for bname, B in [("a", A), ("ad", AD), ("f", F), ("fd", F_DICT), ("noin", A_NOIN)]:
        # fence styles that every parser must now understand
        padd(p, f"{bname}.upper", "tag_case", fenced(B, "JSON"))
        padd(p, f"{bname}.mixed", "tag_case", fenced(B, "Json"))
        padd(p, f"{bname}.tagspaces", "tag_ws", f"Action:\n```json   \n{B}\n```")
        padd(p, f"{bname}.crlf", "crlf", fenced(B, nl="\r\n"))
        padd(p, f"{bname}.crlf_untagged", "crlf", fenced(B, tag="", nl="\r\n"))
        padd(p, f"{bname}.sameline", "sameline", f"Action:\n```{B}```")
        padd(p, f"{bname}.sameline_ws", "sameline", f"Action: ```  {B}  ```")
        # unchanged forms
        padd(p, f"{bname}.plain", "plain", fenced(B, ""))
        padd(p, f"{bname}.json", "plain", fenced(B))
        padd(p, f"{bname}.after", "plain", fenced(B, post="\nObservation: something happened"))
        padd(p, f"{bname}.tagnows", "tag_nows", f"Action:\n```json{B}```")
        padd(p, f"{bname}.nofence", "nofence", B)
        # code samples and sample data before the action block
        padd(p, f"{bname}.py_before", "skip_blocks",
             "Here is a snippet first:\n```python\nprint('hi')\n```\n" + fenced(B))
        padd(p, f"{bname}.py_before2", "skip_blocks",
             "Two snippets.\n```python\nx = {'a': 1}\n```\nand\n```sh\nls\n```\n" + fenced(B, ""))
        padd(p, f"{bname}.data_before", "skip_blocks", f"Sample data:\n```json\n{NOACT}\n```\n" + fenced(B))
        padd(p, f"{bname}.inline_before", "skip_blocks", "First run ```ls``` then think.\n" + fenced(B))
        padd(p, f"{bname}.empty_before", "skip_blocks", "```\n```\n" + fenced(B))
        # several action blocks: first wins
        padd(p, f"{bname}.two", "first_wins", fenced(B) + "\nand then\n" + fenced(A2, pre="Action:"))
        padd(p, f"{bname}.two_untagged", "first_wins", fenced(B, "") + "\n\n" + fenced(F, "", pre=""))
    # strings holding fences
    for fname, FB in [("fence", F_FENCE), ("fence2", F_FENCE2), ("braces", F_BRACES)]:
        padd(p, f"final.{fname}", "string_fence" if fname != "braces" else "plain", fenced(FB))
        padd(p, f"final.{fname}.untagged", "string_fence" if fname != "braces" else "plain", fenced(FB, ""))
        padd(p, f"final.{fname}.after_py", "string_fence",
             "Code first:\n```python\nprint(2)\n```\n" + fenced(FB))
        padd(p, f"final.{fname}.upper", "string_fence", fenced(FB, "JSON"))
    padd(p, "action.fence_in_input", "string_fence",
         fenced('{"action": "write_file", "action_input": "# Title\\n```js\\nlet a = {};\\n```\\nend"}'))
    padd(p, "action.fence_in_input.py_before", "string_fence",
         "```python\npass\n```\n" + fenced('{"action": "write_file", "action_input": "a ``` b"}'))
    # lists
    padd(p, "list", "list", fenced(f"[{AD}, {F_DICT}]"))
    padd(p, "list.one", "list", fenced(f"[{A}]"))
    padd(p, "list.py_before", "list", "```python\nx\n```\n" + fenced(f"[{AD}, {AD}]"))
    padd(p, "list.empty", "list", fenced("[]"))
    padd(p, "list.noaction", "list", fenced(f"[{NOACT}]"))
    # outside of the new behaviour
    padd(p, "trailing_comma", "broken", fenced('{"action": "search", "action_input": "x",}'))
    padd(p, "unclosed", "broken", "Action:\n```json\n" + A + "\n")
    padd(p, "text_in_block", "broken", f"Action:\n```json\n{A}\nthat is all\n```")
    padd(p, "singlequote", "broken", fenced("{'action': 'search', 'action_input': 'x'}"))
    padd(p, "notjson", "broken", "Action:\n```\nsearch weather\n```")
    padd(p, "only_python", "no_action", "Here you go:\n```python\nprint(1)\n```")
    padd(p, "only_data", "no_action", fenced(NOACT))
    padd(p, "two_python", "no_action", "```python\na\n```\nand\n```python\nb\n```")
    padd(p, "plain_text", "nofence", "I believe the answer is 4.")
    padd(p, "empty", "nofence", "")
    padd(p, "final_text", "final_text", "Thought: I know it.\nFinal Answer: it is 4")
    padd(p, "final_text.code", "final_text", "Thought: done\nFinal Answer: use\n```python\nprint(1)\n```\nthat")
    padd(p, "final_text.and_action", "final_text", fenced(A) + "\nFinal Answer: nope")
    padd(p, "final_text.and_action_up", "final_text", fenced(A, "JSON") + "\nFinal Answer: nope")
    padd(p, "final_text.py_and_action", "final_text", "```python\nx\n```\n" + fenced(A) + "\nFinal Answer: x")
    padd(p, "raw_newline_in_input", "raw_newline", fenced('{"action": "Final Answer", "action_input": "line1\nline2"}'))
    padd(p, "raw_newline_in_input.py_before", "raw_newline",
         "```python\nx\n```\n" + fenced('{"action": "Final Answer", "action_input": "line1\nline2"}'))
    padd(p, "quote_in_input", "raw_newline", fenced('{"action": "Final Answer", "action_input": "say "hi" now"}'))
    padd(p, "action_not_str", "odd", fenced('{"action": 3, "action_input": "x"}'))
    padd(p, "action_null_input", "odd", fenced('{"action": "search", "action_input": null}'))
    padd(p, "nested_obj_final", "odd", fenced('{"action": "Final Answer", "action_input": {"a": {"b": "```"}}}'))

# ------------------------------------------------------------------------------------ almost-JSON blocks
LENIENT = {
    "trailing_comma": '{"action": "search", "action_input": "x",}',
    "trailing_nested": '{"action": "lookup", "action_input": {"q": ["a", "b",], "n": 1,},}',
    "trailing_space": '{"action": "search", "action_input": "x" ,  \n }',
    "single": "{'action': 'search', 'action_input': 'weather in Paris'}",
    "single_apos": "{'action': 'search', 'action_input': 'it\\'s fine'}",
    "single_dq": "{'action': 'search', 'action_input': 'say \"hi\" now'}",
    "double_escaped_apos": '{"action": "search", "action_input": "it\\\'s"}',
    "single_escaped_dq": "{'action': 'search', 'action_input': 'say \\\"hi\\\"'}",
    "mixed_quotes": "{'action': \"search\", \"action_input\": 'x'}",
    "pyconst": '{"action": "lookup", "action_input": {"a": True, "b": False, "c": None}}',
    "const_in_string": '{"action": "search", "action_input": "True or None or False"}',
    "unquoted": '{action: "search", action_input: "x"}',
    "unquoted_nested": '{action: "lookup", action_input: {query: "x", limit: 3, deep: {k: [1, {z: 2}]}}}',
    "unquoted_const_key": '{action: "lookup", action_input: {True: 1, None: 2, false: 3}}',
    "unquoted_chars": '{action: "lookup", action_input: {$a_1: 1, _b: 2, c9: 3}}',
    "unquoted_hyphen": '{action: "lookup", action_input: {a-b: 1}}',
    "line_comment": '{"action": "search", // pick the tool\n "action_input": "x"}',
    "line_comment_end": '{"action": "search", "action_input": "x" // done\n}',
    "block_comment": '{"action": /* tool */ "search", "action_input": "x"}',
    "block_comment_glue": '{"action": "search", "action_input": 1/**/2}',
    "comment_in_string": '{"action": "search", "action_input": "http://example.com/*x*/ // y"}',
    "comment_unterminated": '{"action": "search", "action_input": "x"} /* trailing',
    "comma_comment": '{"action": "search", "action_input": "x", // done\n}',
    "python_repr": "{'action': 'lookup', 'action_input': {'q': 'x', 'ok': True, 'tags': ['a', 'b',], 'none': None,},}",
    "list_single": "[{'action': 'lookup', 'action_input': {'q': 'x',},}, {'action': 'search', 'action_input': 'y'}]",
    "final_single": "{'action': 'Final Answer', 'action_input': 'It\\'s sunny, True story.'}",
    "final_none": "{'action': 'Final Answer', 'action_input': None}",
    "bare_value": '{"action": "search", "action_input": hello}',
    "double_comma": '{"action": "search", "action_input": "x",,}',
    "missing_comma": '{"action": "search" "action_input": "x"}',
    "unterminated_string": "{'action': 'search', 'action_input': 'x}",
    "trailing_comma_string": '{"action": "search", "action_input": "a,}"}',
    "single_newline": "{'action': 'Final Answer', 'action_input': 'l1\nl2'}",
    "escape_unicode": "{'action': 'Final Answer', 'action_input': 'caf\\u00e9 \\\\ ok'}",
}
for p in PARSERS:
    for name, B in LENIENT.items():
        padd(p, f"lenient.{name}", "lenient", fenced(B))
        padd(p, f"lenient.{name}.after_py", "lenient", "```python\nprint(1)\n```\n" + fenced(B, ""))
    padd(p, "lenient.first_bad_then_ok", "lenient", fenced("{'action': 'x', oops}") + "\n" + fenced(A))
    padd(p, "lenient.first_fixable_then_ok", "lenient", fenced("{'action': 'x',}") + "\n" + fenced(A))
    padd(p, "lenient.unfenced", "lenient", "{'action': 'search', 'action_input': 'x'}")

# ------------------------------------------------------------------------------------ parse_json_markdown
PJM = {
    "plain_fenced": '```json\n{"a": 1}\n```',
    "untagged": '```\n{"a": 1}\n```',
    "upper": '```JSON\n{"a": 1}\n```',
    "crlf": '```json\r\n{"a": 1}\r\n```',
    "same_line": '```{"a": 1}```',
    "no_fence": '{"a": [1, 2]}',
    "prose": 'Here you go:\n```json\n{"a": 1, "b": {"c": "d"}}\n```\nbye',
    "two_blocks": '```json\n{"a": 1}\n```\ntext\n```json\n{"b": 2}\n```',
    "two_blocks_untagged": '```\n[1, 2]\n```\nand\n```\n{"b": 2}\n```',
    "py_before": '```python\nprint(1)\n```\n```json\n{"b": 2}\n```',
    "sh_before_upper": 'Run:\n```sh\nls\n```\nresult\n```JSON\n{"b": 2}\n```',
    "fence_in_string": '```json\n{"k": "a\\n```x\\n``` b"}\n```',
    "fence_in_string_py": '```python\npass\n```\n```json\n{"k": "a\\n```x\\n``` b"}\n```',
    "action_input_multiline": '```json\n{"action": "Final Answer", "action_input": "l1\nl2 with ```c``` end"}\n```',
    "tag_nows": '```json{"a": 1}```',
    "invalid": '```json\n{"a": 1,}\n```',
    "unclosed": '```json\n{"a": 1}\n',
    "trailing_text": '```json\n{"a": 1}\nmore\n```',
    "scalar": '```json\n3\n```',
    "empty_block_then_json": '```\n```\n```json\n{"a": 1}\n```',
    "lenient_single": "```json\n{'a': 1, 'b': [True, None,],}\n```",
    "lenient_unquoted": "```\n{a: 1, b: {c: 'd'}}\n```",
    "lenient_comments": "```json\n{\"a\": 1, // one\n \"b\": /* two */ 2}\n```",
    "lenient_second": "```json\n{'a': oops}\n```\n```json\n{'b': 2,}\n```",
    "lenient_unfenced": "{'a': 1}",
    "lenient_python_sample": "```python\nx = {'a': 1}\n```\n```json\n{'b': 2}\n```",
    "lenient_action_input": "```json\n{'action': 'Final Answer', 'action_input': 'two\nlines'}\n```",
}
for name, text in PJM.items():
    cat = {"plain_fenced": "plain", "untagged": "plain", "no_fence": "nofence", "prose": "plain",
           "tag_nows": "tag_nows", "invalid": "broken", "unclosed": "broken", "trailing_text": "broken",
           "scalar": "odd", "action_input_multiline": "raw_newline"}.get(name, "pjm_new")
    add({"id": f"pjm.{name}", "op": "pjm", "cat": cat, "text": text})
    if "fence_in_string" not in name:
        add({"id": f"pjm.partial.{name}", "op": "pjm", "cat": cat, "text": text, "partial": True})

# ------------------------------------------------------------------------------------ runs
def reply_action(agent, tool, tool_input, tag="json"):
    inp = json.dumps(tool_input)
    if agent == "zero_shot":
        return f"Thought: use it\nAction: {tool}\nAction Input: {tool_input}"
    if agent == "convo":
        return f"Thought: Do I need to use a tool? Yes\nAction: {tool}\nAction Input: {tool_input}"
    return f"Thought: use it\nAction:\n```{tag}\n" + '{"action": %s, "action_input": %s}' % (json.dumps(tool), inp) + "\n```"


def reply_final(agent, text, tag="json"):
    if agent in ("zero_shot", "chat"):
        return f"Thought: done\nFinal Answer: {text}"
    if agent == "convo":
        return f"Thought: Do I need to use a tool? No\nAI: {text}"
    return f"Thought: done\nAction:\n```{tag}\n" + '{"action": "Final Answer", "action_input": %s}' % json.dumps(text) + "\n```"


RUN_SETS = [[PLAIN, BR_DESC], [NAME_BR, PLACE], [PLAIN2]]
for ag in AGENT_NAMES:
    for i, ts in enumerate(RUN_SETS):
        add({"id": f"run.loop.{ag}.{i}", "op": "run", "cat": "run_braces", "agent": ag, "tools": ts,
             "replies": [reply_action(ag, ts[0]["name"], "the query"), reply_final(ag, "all done")]})
    add({"id": f"run.loop.{ag}.plain", "op": "run", "cat": "run_plain", "agent": ag, "tools": [PLAIN, PLAIN2],
         "replies": [reply_action(ag, "calc", "2+2"), reply_final(ag, "four")]})
    add({"id": f"run.loop.{ag}.init", "op": "run", "cat": "run_braces", "agent": ag, "tools": [BR_DESC, PLAIN],
         "via": "initialize_agent",
         "replies": [reply_action(ag, "search", "q"), reply_final(ag, "fine")]})
for ag in ["structured", "chat", "convo_chat"]:
    add({"id": f"run.codeblock.{ag}", "op": "run", "cat": "run_parse", "agent": ag, "tools": [PLAIN, PLAIN2],
         "replies": ["Let me compute.\n```python\nprint(2+2)\n```\n" + reply_action(ag, "calc", "2+2"),
                     reply_final(ag, "four")]})
    add({"id": f"run.upper.{ag}", "op": "run", "cat": "run_parse", "agent": ag, "tools": [PLAIN],
         "replies": [reply_action(ag, "search", "x", "JSON"), reply_final(ag, "ok", "JSON")]})
add({"id": "run.fencedfinal.structured", "op": "run", "cat": "run_parse", "agent": "structured", "tools": [PLAIN],
     "replies": [reply_final("structured", "Try:\n```python\nprint(1)\n```\nthat is it")]})
add({"id": "run.fencedfinal.convo_chat", "op": "run", "cat": "run_plain", "agent": "convo_chat", "tools": [PLAIN],
     "replies": [reply_final("convo_chat", "Try:\n```python\nprint(1)\n```\nthat is it")]})
add({"id": "run.fencedfinal.chat", "op": "run", "cat": "run_plain", "agent": "chat", "tools": [PLAIN],
     "replies": ["Thought: x\nFinal Answer: Try:\n```python\nprint(1)\n```\nthat is it"]})

# repair requests (structured chat): the fix prompt must carry the same instructions as the system prompt
BAD = '```json\n{"action": "search" "action_input": "x"}\n```'
BAD2 = "```json\n{'action': 'search', oops}\n```"
for i, ts in enumerate([[PLAIN], [PLAIN, PLAIN2], [BR_DESC, NAME_BR], [NAME_BR2, DOUBLE], [S_LOOKUP, S_TEMPL], [S_BOTH]]):
    add({"id": f"run.fix.structured.{i}", "op": "run", "cat": "fix_prompt", "agent": "structured", "tools": ts,
         "replies": [BAD, reply_final("structured", "repaired")]})
    add({"id": f"run.fix.structured.init.{i}", "op": "run", "cat": "fix_prompt", "agent": "structured", "tools": ts,
         "via": "initialize_agent", "replies": [BAD2, reply_final("structured", "repaired")]})
add({"id": "run.fix.structured.twice", "op": "run", "cat": "fix_prompt", "agent": "structured", "tools": [PLAIN, BR_DESC],
     "replies": [BAD, BAD2, reply_final("structured", "never")]})
add({"id": "run.fix.structured.after_tool", "op": "run", "cat": "fix_prompt", "agent": "structured", "tools": [PLAIN, BR_DESC],
     "replies": [reply_action("structured", "search", "q"), BAD, reply_action("structured", "fetch_json", "u"),
                 reply_final("structured", "done")]})
for i, kw in enumerate([
    {"format_instructions": 'Valid names: {tool_names}\n```\n{{{{"action": $N, "action_input": $I}}}}\n```'},
    {"format_instructions": "Plain instructions for {tool_names}."},
    {"prefix": "Custom prefix", "format_instructions": 'Use [{tool_names}] {{{{"a": 1}}}}'},
]):
    add({"id": f"run.fix.structured.custom.{i}", "op": "run", "cat": "fix_prompt", "agent": "structured",
         "tools": [PLAIN, NAME_BR], "kwargs": kw, "input": "hello",
         "replies": [BAD, reply_final("structured", "repaired")]})
add({"id": "run.fix.structured.own_parser", "op": "run", "cat": "fix_own", "agent": "structured", "tools": [PLAIN, BR_DESC],
     "own_parser": True, "replies": [BAD, reply_final("structured", "repaired")]})
add({"id": "run.fix.structured.no_fix_needed", "op": "run", "cat": "fix_plain", "agent": "structured",
     "tools": [PLAIN, BR_DESC], "replies": [reply_final("structured", "fine")]})
add({"id": "run.fix.structured.handle_errors", "op": "run", "cat": "fix_prompt", "agent": "structured",
     "tools": [PLAIN], "handle_parsing_errors": True,
     "replies": [BAD, BAD2, reply_final("structured", "ok")]})

# ------------------------------------------------------------------------------------ format instructions of parsers
CUSTOM_FI = "CUSTOM {tool_names} {{x}} {{{{y}}}} %s"
ALL_PARSERS = ["structured", "chat", "convo_chat", "json_agent", "react_json", "convo", "mrkl", "react_single"]
for p in ALL_PARSERS:
    add({"id": f"finstr.{p}.default", "op": "finstr", "cat": "finstr", "parser": p})
    add({"id": f"finstr.{p}.custom", "op": "finstr", "cat": "finstr", "parser": p,
         "parser_kwargs": {"format_instructions": CUSTOM_FI}})
add({"id": "finstr.convo.ai_prefix", "op": "finstr", "cat": "finstr", "parser": "convo",
     "parser_kwargs": {"ai_prefix": "Bot", "format_instructions": "X {ai_prefix}"}})
for ag, p in [("convo_chat", "convo_chat"), ("chat", "chat"), ("structured", "structured")]:
    add({"id": f"prompt.parser.{ag}", "op": "prompt", "cat": "finstr_prompt", "agent": ag,
         "tools": [PLAIN, BR_DESC], "parser": p, "parser_kwargs": {"format_instructions": "CUSTOM RULES {{{{ok}}}} {tool_names}"}})
# the instructions of a parser given to the conversational chat agent end up in its prompt
add({"id": "prompt.parser.convo_chat.default", "op": "prompt", "cat": "finstr_prompt", "agent": "convo_chat",
     "tools": [PLAIN, NAME_BR], "parser": "convo_chat"})
add({"id": "prompt.parser.convo_chat.json", "op": "prompt", "cat": "finstr_prompt", "agent": "convo_chat",
     "tools": [PLAIN, NAME_BR], "parser": "convo_chat", "parser_kwargs": {"format_instructions": "Reply {{{{\"a\": 1}}}} only. Tools: {tool_names}"}})

# ------------------------------------------------------------------------------------ text-format parsers (guards)
TEXT_PARSE = {
    "action": "Thought: x\nAction: search\nAction Input: weather in Paris",
    "action_quoted": 'Thought: x\nAction: search\nAction Input: "weather in Paris"',
    "action_multiline": "Action: search\nAction Input: line one\nline two",
    "action_spaced": "Action:   search  \n\nAction Input:   spaced  ",
    "action_numbered": "Action 1: search\nAction 1 Input: q",
    "final": "Thought: I know it\nFinal Answer: 4",
    "final_multiline": "Final Answer: first\n\nsecond paragraph",
    "final_then_action": "Final Answer: 4\n\nAction: search\nAction Input: q",
    "action_then_final": "Action: search\nAction Input: q\nFinal Answer: 4",
    "no_input": "Action: search",
    "no_action": "just thinking",
    "ai_prefix": "Thought: Do I need to use a tool? No\nAI: hello there",
    "ai_prefix_bot": "Thought: no\nBot: hello there",
    "backticks": "Action: run\nAction Input: ```ls -la```",
    "json_like": 'Action: fetch\nAction Input: {"url": "http://x"}',
    "empty": "",
}
for p in ["mrkl", "react_single", "convo"]:
    for k, t in TEXT_PARSE.items():
        add({"id": f"parse.{p}.{k}", "op": "parse", "cat": "text_guard", "parser": p, "text": t})

# ------------------------------------------------------------------------------------ early stopping "generate"
def actions_for(ag, n):
    return [reply_action(ag, "search", f"q{i}") for i in range(n)]


for ag in AGENT_NAMES:
    for n_iter in (1, 2):
        add({"id": f"run.generate.{ag}.{n_iter}", "op": "run", "cat": "early_stop", "agent": ag,
             "tools": [PLAIN, PLAIN2], "max_iterations": n_iter, "early_stopping": "generate",
             "replies": actions_for(ag, n_iter) + [reply_final(ag, "stopped answer")]})
    add({"id": f"run.generate.{ag}.noaction", "op": "run", "cat": "early_stop", "agent": ag,
         "tools": [PLAIN], "max_iterations": 1, "early_stopping": "generate", "via": "initialize_agent",
         "replies": actions_for(ag, 1) + [reply_final(ag, "from init")]})
    add({"id": f"run.force.{ag}", "op": "run", "cat": "early_stop_force", "agent": ag,
         "tools": [PLAIN], "max_iterations": 1, "early_stopping": "force",
         "replies": actions_for(ag, 1)})
add({"id": "run.generate.structured.braces_obs", "op": "run", "cat": "early_stop", "agent": "structured",
     "tools": [T("emit", "Emits JSON {}", result='{"a": {"b": 1}} {x}')], "max_iterations": 1,
     "early_stopping": "generate",
     "replies": [reply_action("structured", "emit", "go"), reply_final("structured", "done")]})
add({"id": "run.generate.convo_chat.braces_obs", "op": "run", "cat": "early_stop", "agent": "convo_chat",
     "tools": [T("emit", "Emits JSON {}", result='{"a": {"b": 1}} {x}')], "max_iterations": 1,
     "early_stopping": "generate",
     "replies": [reply_action("convo_chat", "emit", "go"), reply_final("convo_chat", "done")]})

json.dump(cases, open(OUT, "w", encoding="utf-8"), indent=0, ensure_ascii=False)
print(len(cases), "cases")
