#!/usr/bin/env python3
"""Scenario runner for langchain-structured-agent (hidden).

usage: runner.py CASES.json OUT.json

Executes every case against the `langchain` package importable from the current environment
(PYTHONPATH) and writes {case_id: observation}. Observations are plain JSON values; exceptions are
reported by class name only. No network, no real LLM: the language models below replay scripted replies
and record the exact prompts they receive.
"""
import json
import sys
import warnings

warnings.filterwarnings("ignore")

from typing import Any, List, Optional  # noqa: E402

from langchain.agents import AgentExecutor, AgentType, initialize_agent  # noqa: E402
from langchain.agents.chat.base import ChatAgent  # noqa: E402
from langchain.agents.chat.output_parser import ChatOutputParser  # noqa: E402
from langchain.agents.conversational.base import ConversationalAgent  # noqa: E402
from langchain.agents.conversational.output_parser import (  # noqa: E402
    ConvoOutputParser as ConversationalConvoOutputParser,
)
from langchain.agents.mrkl.output_parser import MRKLOutputParser  # noqa: E402
from langchain.agents.output_parsers import ReActSingleInputOutputParser  # noqa: E402
from langchain.agents.conversational_chat.base import ConversationalChatAgent  # noqa: E402
from langchain.agents.conversational_chat.output_parser import (  # noqa: E402
    ConvoOutputParser,
)
from langchain.agents.mrkl.base import ZeroShotAgent  # noqa: E402
from langchain.agents.output_parsers import (  # noqa: E402
    JSONAgentOutputParser,
    ReActJsonSingleInputOutputParser,
)
from langchain.agents.structured_chat.base import StructuredChatAgent  # noqa: E402
from langchain.agents.structured_chat.output_parser import (  # noqa: E402
    StructuredChatOutputParser,
    StructuredChatOutputParserWithRetries,
)
from langchain.chat_models.base import BaseChatModel  # noqa: E402
from langchain.llms.base import LLM  # noqa: E402
from langchain.output_parsers.json import parse_json_markdown, parse_partial_json  # noqa: E402
from langchain.prompts.chat import MessagesPlaceholder  # noqa: E402
from langchain.pydantic_v1 import Field, create_model  # noqa: E402
from langchain.schema import AgentAction, AgentFinish, ChatGeneration, ChatResult  # noqa: E402
from langchain.schema.messages import AIMessage  # noqa: E402
from langchain.tools import StructuredTool, Tool  # noqa: E402


# ---------------------------------------------------------------------------- fake models
class ScriptedChat(BaseChatModel):
    replies: List[str]
    calls: List[Any] = Field(default_factory=list)

    @property
    def _llm_type(self) -> str:
        return "scripted-chat"

    def _generate(self, messages, stop=None, run_manager=None, **kwargs):
        self.calls.append(
            {"messages": [[m.type, m.content] for m in messages], "stop": stop}
        )
        text = self.replies.pop(0)
        return ChatResult(generations=[ChatGeneration(message=AIMessage(content=text))])


class ScriptedLLM(LLM):
    replies: List[str]
    calls: List[Any] = Field(default_factory=list)

    @property
    def _llm_type(self) -> str:
        return "scripted-llm"

    def _call(self, prompt, stop=None, run_manager=None, **kwargs):
        self.calls.append({"prompt": prompt, "stop": stop})
        return self.replies.pop(0)


# ---------------------------------------------------------------------------- tools
TYPES = {"str": str, "int": int, "float": float, "bool": bool, "list": list, "dict": dict}


def make_model(args):
    fields = {}
    for a in args:
        typ = TYPES[a.get("type", "str")]
        if "default" in a:
            fields[a["name"]] = (typ, Field(a["default"], description=a.get("description")))
        else:
            fields[a["name"]] = (typ, Field(..., description=a.get("description")))
    return create_model("Args", **fields)


def make_tool(spec, log):
    name, desc = spec["name"], spec["description"]
    kind = spec.get("kind", "tool")
    if kind == "tool":
        def func(x: str) -> str:
            log.append([name, x])
            return spec.get("result", f"{name} says ok")
        return Tool(name=name, description=desc, func=func)
    if kind == "tool_schema":
        def func(x: str) -> str:
            log.append([name, x])
            return spec.get("result", f"{name} says ok")
        return Tool(name=name, description=desc, func=func, args_schema=make_model(spec["args"]))
    def sfunc(**kw) -> str:
        log.append([name, kw])
        return spec.get("result", f"{name} says ok")
    return StructuredTool(name=name, description=desc, func=sfunc, args_schema=make_model(spec["args"]))


# ---------------------------------------------------------------------------- agents
AGENTS = {
    "structured": (StructuredChatAgent, AgentType.STRUCTURED_CHAT_ZERO_SHOT_REACT_DESCRIPTION, "chat"),
    "chat": (ChatAgent, AgentType.CHAT_ZERO_SHOT_REACT_DESCRIPTION, "chat"),
    "convo_chat": (ConversationalChatAgent, AgentType.CHAT_CONVERSATIONAL_REACT_DESCRIPTION, "chat"),
    "zero_shot": (ZeroShotAgent, AgentType.ZERO_SHOT_REACT_DESCRIPTION, "llm"),
    "convo": (ConversationalAgent, AgentType.CONVERSATIONAL_REACT_DESCRIPTION, "llm"),
}
FINAL = {
    "structured": '```json\n{"action": "Final Answer", "action_input": "ok"}\n```',
    "chat": "Thought: done\nFinal Answer: ok",
    "convo_chat": '```json\n{"action": "Final Answer", "action_input": "ok"}\n```',
    "zero_shot": "Thought: done\nFinal Answer: ok",
    "convo": "Thought: Do I need to use a tool? No\nAI: ok",
}


def fix_kwargs(kw):
    """JSON cannot hold MessagesPlaceholder; spec uses {"$placeholder": var}."""
    out = {}
    for k, v in kw.items():
        if isinstance(v, list):
            v = [MessagesPlaceholder(variable_name=i["$placeholder"]) if isinstance(i, dict) and "$placeholder" in i else i for i in v]
        out[k] = v
    return out


def build_llm(kind, replies):
    return ScriptedChat(replies=list(replies)) if kind == "chat" else ScriptedLLM(replies=list(replies))


def build_agent(case, llm, tools):
    cls, atype, _ = AGENTS[case["agent"]]
    kwargs = fix_kwargs(case.get("kwargs", {}))
    early = case.get("early_stopping", "force")
    if case.get("parser"):
        kwargs["output_parser"] = parser_for(case["parser"], **case.get("parser_kwargs", {}))
    if case.get("via", "from_llm_and_tools") == "initialize_agent":
        ex = initialize_agent(tools, llm, agent=atype, agent_kwargs=kwargs, max_iterations=case.get("max_iterations", 5),
                              handle_parsing_errors=case.get("handle_parsing_errors", False),
                              early_stopping_method=early)
        return ex.agent, ex
    agent = cls.from_llm_and_tools(llm, tools, **kwargs)
    ex = AgentExecutor.from_agent_and_tools(agent=agent, tools=tools, max_iterations=case.get("max_iterations", 5),
                                            handle_parsing_errors=case.get("handle_parsing_errors", False),
                                            early_stopping_method=early)
    return agent, ex


def prompt_record(llm, kind):
    out = []
    for c in llm.calls:
        out.append(c["messages"] if kind == "chat" else c["prompt"])
    return out


def op_prompt(case):
    _, _, kind = AGENTS[case["agent"]]
    log = []
    tools = [make_tool(t, log) for t in case["tools"]]
    final = FINAL[case["agent"]]
    if case["agent"] == "convo":
        final = final.replace("AI:", case.get("kwargs", {}).get("ai_prefix", "AI") + ":")
    llm = build_llm(kind, [final])
    agent, _ = build_agent(case, llm, tools)
    inputs = {"input": "hi there", **case.get("inputs", {})}
    if case["agent"] in ("convo_chat",):
        inputs.setdefault("chat_history", [])
    if case["agent"] in ("convo",):
        inputs.setdefault("chat_history", "")
    agent.plan([], **inputs)
    return {
        "input_variables": sorted(agent.llm_chain.prompt.input_variables),
        "prompt": prompt_record(llm, kind)[0],
    }


def parser_for(name, **kwargs):
    return {
        "structured": StructuredChatOutputParser,
        "chat": ChatOutputParser,
        "convo_chat": ConvoOutputParser,
        "json_agent": JSONAgentOutputParser,
        "react_json": ReActJsonSingleInputOutputParser,
        "convo": ConversationalConvoOutputParser,
        "mrkl": MRKLOutputParser,
        "react_single": ReActSingleInputOutputParser,
    }[name](**kwargs)


def describe(res, text):
    if isinstance(res, AgentAction):
        return {"type": "action", "tool": res.tool, "input": res.tool_input, "log_is_text": res.log == text}
    if isinstance(res, AgentFinish):
        return {"type": "finish", "output": res.return_values, "log_is_text": res.log == text}
    return {"type": "other", "repr": repr(res)}


def op_parse(case):
    p = parser_for(case["parser"])
    return describe(p.parse(case["text"]), case["text"])


def op_finstr(case):
    p = parser_for(case["parser"], **case.get("parser_kwargs", {}))
    return {"text": p.get_format_instructions(), "fields": sorted(type(p).__fields__)}


def op_pjm(case):
    parser = parse_partial_json if case.get("partial") else json.loads
    return {"value": parse_json_markdown(case["text"], parser=parser)}


def op_run(case):
    _, _, kind = AGENTS[case["agent"]]
    log = []
    tools = [make_tool(t, log) for t in case["tools"]]
    llm = build_llm(kind, case["replies"])
    agent, ex = build_agent(case, llm, tools)
    if case.get("own_parser"):
        agent.output_parser = StructuredChatOutputParserWithRetries.from_llm(llm=llm)
    inputs = {"input": case.get("input", "question")}
    if case["agent"] == "convo_chat":
        inputs["chat_history"] = []
    if case["agent"] == "convo":
        inputs["chat_history"] = ""
    res = {}
    try:
        out = ex(inputs, return_only_outputs=True)
        res["output"] = out.get("output")
    except Exception as e:  # noqa: BLE001
        res["exc"] = type(e).__name__
    res["tool_calls"] = log
    res["prompts"] = prompt_record(llm, kind)
    res["unused_replies"] = len(llm.replies)
    return res


OPS = {"prompt": op_prompt, "parse": op_parse, "pjm": op_pjm, "run": op_run, "finstr": op_finstr}


def main():
    cases = json.load(open(sys.argv[1], encoding="utf-8"))
    out = {}
    for case in cases:
        try:
            out[case["id"]] = OPS[case["op"]](case)
        except Exception as e:  # noqa: BLE001
            out[case["id"]] = {"exc": type(e).__name__}
    json.dump(out, open(sys.argv[2], "w", encoding="utf-8"), sort_keys=True, ensure_ascii=False)


if __name__ == "__main__":
    main()
