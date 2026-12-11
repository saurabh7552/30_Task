#!/bin/bash
# Reference solution: the source the deployed (reference) build was made from. Part 1 is the upstream fix
# langchain-ai/langchain#10480 (StructuredChatAgent tool args rendered with single braces); the rest extends the
# same escaping to the sibling chat agents, makes the structured chat agent's repair request carry its rendered
# format instructions, replaces the fenced-JSON lookup of the five JSON-action output parsers and
# parse_json_markdown by "first valid block" scanning, and adapts later upstream changes:
# #16945/#17168 (format_instructions field on the agent output parsers), #17186 (optional newline in the
# ReAct-JSON pattern), #29680 (null action_input of the JSON agent), a repair step for almost-JSON blocks (comments,
# trailing commas, single quotes, unquoted keys, Python constants), plus early_stopping_method="generate" for
# agents whose scratchpad is a message list.
set -euo pipefail
cd "${REPO:-/workspace/repo}"
git apply --whitespace=nowarn <<'ORACLE_PATCH'
diff --git a/langchain/agents/agent.py b/langchain/agents/agent.py
index 48de6b1..b81a334 100644
--- a/langchain/agents/agent.py
+++ b/langchain/agents/agent.py
@@ -44,7 +44,7 @@ from langchain.schema import (
     OutputParserException,
 )
 from langchain.schema.language_model import BaseLanguageModel
-from langchain.schema.messages import BaseMessage
+from langchain.schema.messages import BaseMessage, HumanMessage
 from langchain.schema.runnable import Runnable
 from langchain.tools.base import BaseTool
 from langchain.utilities.asyncio import asyncio_timeout
@@ -756,16 +756,15 @@ class Agent(BaseSingleActionAgent):
             )
         elif early_stopping_method == "generate":
             # Generate does one final forward pass
-            thoughts = ""
-            for action, observation in intermediate_steps:
-                thoughts += action.log
-                thoughts += (
-                    f"\n{self.observation_prefix}{observation}\n{self.llm_prefix}"
-                )
+            thoughts = self._construct_scratchpad(intermediate_steps)
             # Adding to the previous steps, we now tell the LLM to make a final pred
-            thoughts += (
-                "\n\nI now need to return a final answer based on the previous steps:"
+            final_request = (
+                "I now need to return a final answer based on the previous steps:"
             )
+            if isinstance(thoughts, str):
+                thoughts += "\n\n" + final_request
+            else:
+                thoughts = [*thoughts, HumanMessage(content=final_request)]
             new_inputs = {"agent_scratchpad": thoughts, "stop": self._stop}
             full_inputs = {**kwargs, **new_inputs}
             full_output = self.llm_chain.predict(**full_inputs)
diff --git a/langchain/agents/chat/base.py b/langchain/agents/chat/base.py
index dfe97b2..1f28eba 100644
--- a/langchain/agents/chat/base.py
+++ b/langchain/agents/chat/base.py
@@ -8,7 +8,7 @@ from langchain.agents.chat.prompt import (
     SYSTEM_MESSAGE_PREFIX,
     SYSTEM_MESSAGE_SUFFIX,
 )
-from langchain.agents.utils import validate_tools_single_input
+from langchain.agents.utils import escape_braces, validate_tools_single_input
 from langchain.callbacks.base import BaseCallbackManager
 from langchain.chains.llm import LLMChain
 from langchain.prompts.chat import (
@@ -76,8 +76,13 @@ class ChatAgent(Agent):
         format_instructions: str = FORMAT_INSTRUCTIONS,
         input_variables: Optional[List[str]] = None,
     ) -> BasePromptTemplate:
-        tool_strings = "\n".join([f"{tool.name}: {tool.description}" for tool in tools])
-        tool_names = ", ".join([tool.name for tool in tools])
+        tool_strings = "\n".join(
+            [
+                f"{escape_braces(tool.name)}: {escape_braces(tool.description)}"
+                for tool in tools
+            ]
+        )
+        tool_names = ", ".join([escape_braces(tool.name) for tool in tools])
         format_instructions = format_instructions.format(tool_names=tool_names)
         template = "\n\n".join(
             [
diff --git a/langchain/agents/chat/output_parser.py b/langchain/agents/chat/output_parser.py
index 6ef7a15..088e286 100644
--- a/langchain/agents/chat/output_parser.py
+++ b/langchain/agents/chat/output_parser.py
@@ -4,6 +4,7 @@ from typing import Union
 
 from langchain.agents.agent import AgentOutputParser
 from langchain.agents.chat.prompt import FORMAT_INSTRUCTIONS
+from langchain.output_parsers.json import find_fenced_json
 from langchain.schema import AgentAction, AgentFinish, OutputParserException
 
 FINAL_ANSWER_ACTION = "Final Answer:"
@@ -12,21 +13,29 @@ FINAL_ANSWER_ACTION = "Final Answer:"
 class ChatOutputParser(AgentOutputParser):
     """Output parser for the chat agent."""
 
+    format_instructions: str = FORMAT_INSTRUCTIONS
+    """Default formatting instructions"""
+
     pattern = re.compile(r"^.*?`{3}(?:json)?\n(.*?)`{3}.*?$", re.DOTALL)
     """Regex pattern to parse the output."""
 
     def get_format_instructions(self) -> str:
-        return FORMAT_INSTRUCTIONS
+        """Returns formatting instructions for the given output parser."""
+        return self.format_instructions
 
     def parse(self, text: str) -> Union[AgentAction, AgentFinish]:
         includes_answer = FINAL_ANSWER_ACTION in text
         try:
-            found = self.pattern.search(text)
-            if not found:
-                # Fast fail to parse Final Answer.
-                raise ValueError("action not found")
-            action = found.group(1)
-            response = json.loads(action.strip())
+            response = find_fenced_json(
+                text, lambda obj: isinstance(obj, dict) and "action" in obj
+            )
+            if response is None:
+                found = self.pattern.search(text)
+                if not found:
+                    # Fast fail to parse Final Answer.
+                    raise ValueError("action not found")
+                action = found.group(1)
+                response = json.loads(action.strip())
             includes_action = "action" in response
             if includes_answer and includes_action:
                 raise OutputParserException(
diff --git a/langchain/agents/conversational/base.py b/langchain/agents/conversational/base.py
index ab5f041..992fdca 100644
--- a/langchain/agents/conversational/base.py
+++ b/langchain/agents/conversational/base.py
@@ -7,7 +7,7 @@ from langchain.agents.agent import Agent, AgentOutputParser
 from langchain.agents.agent_types import AgentType
 from langchain.agents.conversational.output_parser import ConvoOutputParser
 from langchain.agents.conversational.prompt import FORMAT_INSTRUCTIONS, PREFIX, SUFFIX
-from langchain.agents.utils import validate_tools_single_input
+from langchain.agents.utils import escape_braces, validate_tools_single_input
 from langchain.callbacks.base import BaseCallbackManager
 from langchain.chains import LLMChain
 from langchain.prompts import PromptTemplate
@@ -71,9 +71,12 @@ class ConversationalAgent(Agent):
             A PromptTemplate with the template assembled from the pieces here.
         """
         tool_strings = "\n".join(
-            [f"> {tool.name}: {tool.description}" for tool in tools]
+            [
+                f"> {escape_braces(tool.name)}: {escape_braces(tool.description)}"
+                for tool in tools
+            ]
         )
-        tool_names = ", ".join([tool.name for tool in tools])
+        tool_names = ", ".join([escape_braces(tool.name) for tool in tools])
         format_instructions = format_instructions.format(
             tool_names=tool_names, ai_prefix=ai_prefix, human_prefix=human_prefix
         )
diff --git a/langchain/agents/conversational/output_parser.py b/langchain/agents/conversational/output_parser.py
index c07297d..800bf18 100644
--- a/langchain/agents/conversational/output_parser.py
+++ b/langchain/agents/conversational/output_parser.py
@@ -12,8 +12,12 @@ class ConvoOutputParser(AgentOutputParser):
     ai_prefix: str = "AI"
     """Prefix to use before AI output."""
 
+    format_instructions: str = FORMAT_INSTRUCTIONS
+    """Default formatting instructions"""
+
     def get_format_instructions(self) -> str:
-        return FORMAT_INSTRUCTIONS
+        """Returns formatting instructions for the given output parser."""
+        return self.format_instructions
 
     def parse(self, text: str) -> Union[AgentAction, AgentFinish]:
         if f"{self.ai_prefix}:" in text:
diff --git a/langchain/agents/conversational_chat/base.py b/langchain/agents/conversational_chat/base.py
index 5b99593..2c20551 100644
--- a/langchain/agents/conversational_chat/base.py
+++ b/langchain/agents/conversational_chat/base.py
@@ -10,7 +10,7 @@ from langchain.agents.conversational_chat.prompt import (
     SUFFIX,
     TEMPLATE_TOOL_RESPONSE,
 )
-from langchain.agents.utils import validate_tools_single_input
+from langchain.agents.utils import escape_braces, validate_tools_single_input
 from langchain.callbacks.base import BaseCallbackManager
 from langchain.chains import LLMChain
 from langchain.prompts.chat import (
@@ -65,9 +65,12 @@ class ConversationalChatAgent(Agent):
         output_parser: Optional[BaseOutputParser] = None,
     ) -> BasePromptTemplate:
         tool_strings = "\n".join(
-            [f"> {tool.name}: {tool.description}" for tool in tools]
+            [
+                f"> {escape_braces(tool.name)}: {escape_braces(tool.description)}"
+                for tool in tools
+            ]
         )
-        tool_names = ", ".join([tool.name for tool in tools])
+        tool_names = ", ".join([escape_braces(tool.name) for tool in tools])
         _output_parser = output_parser or cls._get_default_output_parser()
         format_instructions = human_message.format(
             format_instructions=_output_parser.get_format_instructions()
diff --git a/langchain/agents/conversational_chat/output_parser.py b/langchain/agents/conversational_chat/output_parser.py
index 6a200af..b127600 100644
--- a/langchain/agents/conversational_chat/output_parser.py
+++ b/langchain/agents/conversational_chat/output_parser.py
@@ -4,7 +4,7 @@ from typing import Union
 
 from langchain.agents import AgentOutputParser
 from langchain.agents.conversational_chat.prompt import FORMAT_INSTRUCTIONS
-from langchain.output_parsers.json import parse_json_markdown
+from langchain.output_parsers.json import find_fenced_json, parse_json_markdown
 from langchain.schema import AgentAction, AgentFinish, OutputParserException
 
 
@@ -12,9 +12,12 @@ from langchain.schema import AgentAction, AgentFinish, OutputParserException
 class ConvoOutputParser(AgentOutputParser):
     """Output parser for the conversational agent."""
 
+    format_instructions: str = FORMAT_INSTRUCTIONS
+    """Default formatting instructions"""
+
     def get_format_instructions(self) -> str:
         """Returns formatting instructions for the given output parser."""
-        return FORMAT_INSTRUCTIONS
+        return self.format_instructions
 
     def parse(self, text: str) -> Union[AgentAction, AgentFinish]:
         """Attempts to parse the given text into an AgentAction or AgentFinish.
@@ -25,7 +28,15 @@ class ConvoOutputParser(AgentOutputParser):
         try:
             # Attempt to parse the text into a structured format (assumed to be JSON
             # stored as markdown)
-            response = parse_json_markdown(text)
+            response = find_fenced_json(
+                text,
+                lambda obj: isinstance(obj, dict)
+                and "action" in obj
+                and "action_input" in obj,
+                massage=True,
+            )
+            if response is None:
+                response = parse_json_markdown(text)
 
             # If the response contains an 'action' and 'action_input'
             if "action" in response and "action_input" in response:
diff --git a/langchain/agents/mrkl/base.py b/langchain/agents/mrkl/base.py
index 177291c..e25d9d3 100644
--- a/langchain/agents/mrkl/base.py
+++ b/langchain/agents/mrkl/base.py
@@ -8,7 +8,7 @@ from langchain.agents.agent_types import AgentType
 from langchain.agents.mrkl.output_parser import MRKLOutputParser
 from langchain.agents.mrkl.prompt import FORMAT_INSTRUCTIONS, PREFIX, SUFFIX
 from langchain.agents.tools import Tool
-from langchain.agents.utils import validate_tools_single_input
+from langchain.agents.utils import escape_braces, validate_tools_single_input
 from langchain.callbacks.base import BaseCallbackManager
 from langchain.chains import LLMChain
 from langchain.prompts import PromptTemplate
@@ -76,8 +76,13 @@ class ZeroShotAgent(Agent):
         Returns:
             A PromptTemplate with the template assembled from the pieces here.
         """
-        tool_strings = "\n".join([f"{tool.name}: {tool.description}" for tool in tools])
-        tool_names = ", ".join([tool.name for tool in tools])
+        tool_strings = "\n".join(
+            [
+                f"{escape_braces(tool.name)}: {escape_braces(tool.description)}"
+                for tool in tools
+            ]
+        )
+        tool_names = ", ".join([escape_braces(tool.name) for tool in tools])
         format_instructions = format_instructions.format(tool_names=tool_names)
         template = "\n\n".join([prefix, tool_strings, format_instructions, suffix])
         if input_variables is None:
diff --git a/langchain/agents/mrkl/output_parser.py b/langchain/agents/mrkl/output_parser.py
index 60b1f58..9cffe68 100644
--- a/langchain/agents/mrkl/output_parser.py
+++ b/langchain/agents/mrkl/output_parser.py
@@ -20,8 +20,12 @@ FINAL_ANSWER_AND_PARSABLE_ACTION_ERROR_MESSAGE = (
 class MRKLOutputParser(AgentOutputParser):
     """MRKL Output parser for the chat agent."""
 
+    format_instructions: str = FORMAT_INSTRUCTIONS
+    """Default formatting instructions"""
+
     def get_format_instructions(self) -> str:
-        return FORMAT_INSTRUCTIONS
+        """Returns formatting instructions for the given output parser."""
+        return self.format_instructions
 
     def parse(self, text: str) -> Union[AgentAction, AgentFinish]:
         includes_answer = FINAL_ANSWER_ACTION in text
diff --git a/langchain/agents/output_parsers/json.py b/langchain/agents/output_parsers/json.py
index c237cc8..cd2f716 100644
--- a/langchain/agents/output_parsers/json.py
+++ b/langchain/agents/output_parsers/json.py
@@ -4,12 +4,18 @@ import logging
 from typing import Union
 
 from langchain.agents.agent import AgentOutputParser
-from langchain.output_parsers.json import parse_json_markdown
+from langchain.output_parsers.json import find_fenced_json, parse_json_markdown
 from langchain.schema import AgentAction, AgentFinish, OutputParserException
 
 logger = logging.getLogger(__name__)
 
 
+def _is_action(obj: object) -> bool:
+    if isinstance(obj, list):
+        obj = obj[0] if obj else None
+    return isinstance(obj, dict) and "action" in obj
+
+
 class JSONAgentOutputParser(AgentOutputParser):
     """Parses tool invocations and final answers in JSON format.
 
@@ -40,7 +46,9 @@ class JSONAgentOutputParser(AgentOutputParser):
 
     def parse(self, text: str) -> Union[AgentAction, AgentFinish]:
         try:
-            response = parse_json_markdown(text)
+            response = find_fenced_json(text, _is_action, massage=True)
+            if response is None:
+                response = parse_json_markdown(text)
             if isinstance(response, list):
                 # gpt turbo frequently ignores the directive to emit a single action
                 logger.warning("Got multiple action responses: %s", response)
@@ -48,9 +56,10 @@ class JSONAgentOutputParser(AgentOutputParser):
             if response["action"] == "Final Answer":
                 return AgentFinish({"output": response["action_input"]}, text)
             else:
-                return AgentAction(
-                    response["action"], response.get("action_input", {}), text
-                )
+                action_input = response.get("action_input", {})
+                if action_input is None:
+                    action_input = {}
+                return AgentAction(response["action"], action_input, text)
         except Exception as e:
             raise OutputParserException(f"Could not parse LLM output: {text}") from e
 
diff --git a/langchain/agents/output_parsers/react_json_single_input.py b/langchain/agents/output_parsers/react_json_single_input.py
index 8878d5a..5ce56b9 100644
--- a/langchain/agents/output_parsers/react_json_single_input.py
+++ b/langchain/agents/output_parsers/react_json_single_input.py
@@ -4,6 +4,7 @@ from typing import Union
 
 from langchain.agents.agent import AgentOutputParser
 from langchain.agents.chat.prompt import FORMAT_INSTRUCTIONS
+from langchain.output_parsers.json import find_fenced_json
 from langchain.schema import AgentAction, AgentFinish, OutputParserException
 
 FINAL_ANSWER_ACTION = "Final Answer:"
@@ -40,7 +41,7 @@ class ReActJsonSingleInputOutputParser(AgentOutputParser):
 
     """
 
-    pattern = re.compile(r"^.*?`{3}(?:json)?\n(.*?)`{3}.*?$", re.DOTALL)
+    pattern = re.compile(r"^.*?`{3}(?:json)?\n?(.*?)`{3}.*?$", re.DOTALL)
     """Regex pattern to parse the output."""
 
     def get_format_instructions(self) -> str:
@@ -49,12 +50,16 @@ class ReActJsonSingleInputOutputParser(AgentOutputParser):
     def parse(self, text: str) -> Union[AgentAction, AgentFinish]:
         includes_answer = FINAL_ANSWER_ACTION in text
         try:
-            found = self.pattern.search(text)
-            if not found:
-                # Fast fail to parse Final Answer.
-                raise ValueError("action not found")
-            action = found.group(1)
-            response = json.loads(action.strip())
+            response = find_fenced_json(
+                text, lambda obj: isinstance(obj, dict) and "action" in obj
+            )
+            if response is None:
+                found = self.pattern.search(text)
+                if not found:
+                    # Fast fail to parse Final Answer.
+                    raise ValueError("action not found")
+                action = found.group(1)
+                response = json.loads(action.strip())
             includes_action = "action" in response
             if includes_answer and includes_action:
                 raise OutputParserException(
diff --git a/langchain/agents/structured_chat/base.py b/langchain/agents/structured_chat/base.py
index d325e34..d6fad4a 100644
--- a/langchain/agents/structured_chat/base.py
+++ b/langchain/agents/structured_chat/base.py
@@ -1,11 +1,12 @@
-import re
 from typing import Any, List, Optional, Sequence, Tuple
 
 from langchain.agents.agent import Agent, AgentOutputParser
 from langchain.agents.structured_chat.output_parser import (
+    StructuredChatOutputParser,
     StructuredChatOutputParserWithRetries,
 )
 from langchain.agents.structured_chat.prompt import FORMAT_INSTRUCTIONS, PREFIX, SUFFIX
+from langchain.agents.utils import escape_braces
 from langchain.callbacks.base import BaseCallbackManager
 from langchain.chains.llm import LLMChain
 from langchain.prompts.chat import (
@@ -60,9 +61,31 @@ class StructuredChatAgent(Agent):
 
     @classmethod
     def _get_default_output_parser(
-        cls, llm: Optional[BaseLanguageModel] = None, **kwargs: Any
+        cls,
+        llm: Optional[BaseLanguageModel] = None,
+        format_instructions: Optional[str] = None,
+        **kwargs: Any,
     ) -> AgentOutputParser:
-        return StructuredChatOutputParserWithRetries.from_llm(llm=llm)
+        base_parser = None
+        if format_instructions is not None:
+            base_parser = StructuredChatOutputParser(
+                format_instructions=format_instructions
+            )
+        return StructuredChatOutputParserWithRetries.from_llm(
+            llm=llm, base_parser=base_parser
+        )
+
+    @classmethod
+    def _render_format_instructions(
+        cls, format_instructions: str, tools: Sequence[BaseTool]
+    ) -> str:
+        """The format instructions as they appear in the final system message."""
+        tool_names = ", ".join([escape_braces(tool.name) for tool in tools])
+        rendered = format_instructions.format(tool_names=tool_names)
+        try:
+            return rendered.format()
+        except (KeyError, IndexError, ValueError):
+            return rendered
 
     @property
     def _stop(self) -> List[str]:
@@ -81,10 +104,13 @@ class StructuredChatAgent(Agent):
     ) -> BasePromptTemplate:
         tool_strings = []
         for tool in tools:
-            args_schema = re.sub("}", "}}}}", re.sub("{", "{{{{", str(tool.args)))
-            tool_strings.append(f"{tool.name}: {tool.description}, args: {args_schema}")
+            args_schema = escape_braces(str(tool.args))
+            tool_strings.append(
+                f"{escape_braces(tool.name)}: "
+                f"{escape_braces(tool.description)}, args: {args_schema}"
+            )
         formatted_tools = "\n".join(tool_strings)
-        tool_names = ", ".join([tool.name for tool in tools])
+        tool_names = ", ".join([escape_braces(tool.name) for tool in tools])
         format_instructions = format_instructions.format(tool_names=tool_names)
         template = "\n\n".join([prefix, formatted_tools, format_instructions, suffix])
         if input_variables is None:
@@ -129,7 +155,15 @@ class StructuredChatAgent(Agent):
             callback_manager=callback_manager,
         )
         tool_names = [tool.name for tool in tools]
-        _output_parser = output_parser or cls._get_default_output_parser(llm=llm)
+        if output_parser is not None:
+            _output_parser = output_parser
+        else:
+            _output_parser = cls._get_default_output_parser(
+                llm=llm,
+                format_instructions=cls._render_format_instructions(
+                    format_instructions, tools
+                ),
+            )
         return cls(
             llm_chain=llm_chain,
             allowed_tools=tool_names,
diff --git a/langchain/agents/structured_chat/output_parser.py b/langchain/agents/structured_chat/output_parser.py
index ab5d449..e63a29d 100644
--- a/langchain/agents/structured_chat/output_parser.py
+++ b/langchain/agents/structured_chat/output_parser.py
@@ -8,6 +8,7 @@ from typing import Optional, Union
 from langchain.agents.agent import AgentOutputParser
 from langchain.agents.structured_chat.prompt import FORMAT_INSTRUCTIONS
 from langchain.output_parsers import OutputFixingParser
+from langchain.output_parsers.json import find_fenced_json
 from langchain.pydantic_v1 import Field
 from langchain.schema import AgentAction, AgentFinish, OutputParserException
 from langchain.schema.language_model import BaseLanguageModel
@@ -18,16 +19,29 @@ logger = logging.getLogger(__name__)
 class StructuredChatOutputParser(AgentOutputParser):
     """Output parser for the structured chat agent."""
 
+    format_instructions: str = FORMAT_INSTRUCTIONS
+    """Formatting instructions shown to the model."""
+
     pattern = re.compile(r"```(?:json\s+)?(\W.*?)```", re.DOTALL)
 
     def get_format_instructions(self) -> str:
-        return FORMAT_INSTRUCTIONS
+        return self.format_instructions
+
+    @staticmethod
+    def _is_action(obj: object) -> bool:
+        if isinstance(obj, list):
+            obj = obj[0] if obj else None
+        return isinstance(obj, dict) and "action" in obj
 
     def parse(self, text: str) -> Union[AgentAction, AgentFinish]:
         try:
+            found = find_fenced_json(text, self._is_action, strict=False)
             action_match = self.pattern.search(text)
-            if action_match is not None:
-                response = json.loads(action_match.group(1).strip(), strict=False)
+            if found is not None or action_match is not None:
+                if found is not None:
+                    response = found
+                else:
+                    response = json.loads(action_match.group(1).strip(), strict=False)
                 if isinstance(response, list):
                     # gpt turbo frequently ignores the directive to emit a single action
                     logger.warning("Got multiple action responses: %s", response)
@@ -57,7 +71,7 @@ class StructuredChatOutputParserWithRetries(AgentOutputParser):
     """The output fixing parser to use."""
 
     def get_format_instructions(self) -> str:
-        return FORMAT_INSTRUCTIONS
+        return self.base_parser.get_format_instructions()
 
     def parse(self, text: str) -> Union[AgentAction, AgentFinish]:
         try:
@@ -82,7 +96,7 @@ class StructuredChatOutputParserWithRetries(AgentOutputParser):
             output_fixing_parser = OutputFixingParser.from_llm(
                 llm=llm, parser=base_parser
             )
-            return cls(output_fixing_parser=output_fixing_parser)
+            return cls(base_parser=base_parser, output_fixing_parser=output_fixing_parser)
         elif base_parser is not None:
             return cls(base_parser=base_parser)
         else:
diff --git a/langchain/agents/utils.py b/langchain/agents/utils.py
index 5e85245..61b8fb9 100644
--- a/langchain/agents/utils.py
+++ b/langchain/agents/utils.py
@@ -10,3 +10,8 @@ def validate_tools_single_input(class_name: str, tools: Sequence[BaseTool]) -> N
             raise ValueError(
                 f"{class_name} does not support multi-input tool {tool.name}."
             )
+
+
+def escape_braces(text: str) -> str:
+    """Escape curly braces so that template parsing yields them verbatim."""
+    return text.replace("{", "{{").replace("}", "}}")
diff --git a/langchain/output_parsers/json.py b/langchain/output_parsers/json.py
index 53c2b1c..304cf71 100644
--- a/langchain/output_parsers/json.py
+++ b/langchain/output_parsers/json.py
@@ -3,7 +3,7 @@ from __future__ import annotations
 import json
 import re
 from json import JSONDecodeError
-from typing import Any, Callable, List, Optional
+from typing import Any, Callable, Iterator, List, Optional
 
 import jsonpatch
 
@@ -113,6 +113,103 @@ def parse_partial_json(s: str, *, strict: bool = False) -> Any:
         return None
 
 
+def iter_fenced_bodies(text: str) -> Iterator[str]:
+    """Yield the possible contents of fenced blocks in `text`.
+
+    Every ``` marker is tried as an opening fence, leftmost first, and for each
+    opening fence every later ``` marker is tried as the closing fence, nearest
+    first. An optional `json` tag (any letter case) right after the opening
+    fence and followed by whitespace is dropped, and the content is stripped.
+    """
+    marks = [m.start() for m in re.finditer(r"`{3}", text)]
+    for i, start in enumerate(marks):
+        for end in marks[i + 1 :]:
+            body = text[start + 3 : end]
+            body = re.sub(r"^json(?=\s)", "", body, flags=re.IGNORECASE)
+            yield body.strip()
+
+
+_PY_CONSTANTS = {"True": "true", "False": "false", "None": "null"}
+_IDENT = re.compile(r"[A-Za-z_$][A-Za-z0-9_$]*")
+_TRAILING_COMMA = re.compile(r'("(?:[^"\\]|\\.)*")|,(\s*[}\]])', re.DOTALL)
+
+
+def _repair_json(text: str) -> str:
+    """Turn the almost-JSON that models write into loadable JSON.
+
+    Comments are dropped, single-quoted strings become double-quoted, unquoted
+    object keys get quoted, Python constants are lowered and trailing commas are
+    removed.
+    """
+    out: List[str] = []
+    i, n = 0, len(text)
+    while i < n:
+        c = text[i]
+        if c in "\"'":
+            j, buf = i + 1, []
+            while j < n and text[j] != c:
+                if text[j] == "\\" and j + 1 < n:
+                    buf.append("'" if text[j + 1] == "'" else text[j : j + 2])
+                    j += 2
+                    continue
+                buf.append('\\"' if text[j] == '"' else text[j])
+                j += 1
+            out.append('"' + "".join(buf) + '"')
+            i = j + 1
+        elif text.startswith("//", i):
+            j = text.find("\n", i)
+            i = n if j < 0 else j
+        elif text.startswith("/*", i):
+            j = text.find("*/", i + 2)
+            i = n if j < 0 else j + 2
+            out.append(" ")
+        else:
+            m = _IDENT.match(text, i)
+            if m is None:
+                out.append(c)
+                i += 1
+                continue
+            word, i = m.group(0), m.end()
+            k = i
+            while k < n and text[k] in " \t\r\n":
+                k += 1
+            if k < n and text[k] == ":":
+                out.append('"' + word + '"')
+            else:
+                out.append(_PY_CONSTANTS.get(word, word))
+    return _TRAILING_COMMA.sub(lambda m: m.group(1) or m.group(2), "".join(out))
+
+
+def _loads_lenient(body: str, strict: bool) -> Any:
+    try:
+        return json.loads(body, strict=strict)
+    except ValueError:
+        return json.loads(_repair_json(body), strict=strict)
+
+
+def find_fenced_json(
+    text: str,
+    accept: Callable[[Any], bool] = lambda obj: True,
+    *,
+    strict: bool = True,
+    massage: bool = False,
+) -> Optional[Any]:
+    """The first fenced block of `text` that holds JSON accepted by `accept`.
+
+    Returns None when there is none.
+    """
+    for body in iter_fenced_bodies(text):
+        if massage:
+            body = _custom_parser(body)
+        try:
+            obj = _loads_lenient(body, strict)
+        except ValueError:
+            continue
+        if accept(obj):
+            return obj
+    return None
+
+
 def parse_json_markdown(
     json_string: str, *, parser: Callable[[str], Any] = json.loads
 ) -> dict:
@@ -125,6 +222,19 @@ def parse_json_markdown(
     Returns:
         The parsed JSON object as a Python dictionary.
     """
+    # The first fenced block that is valid JSON wins.
+    for body in iter_fenced_bodies(json_string):
+        body = _custom_parser(body)
+        try:
+            json.loads(body, strict=False)
+        except ValueError:
+            try:
+                json.loads(_repair_json(body), strict=False)
+            except ValueError:
+                continue
+            body = _repair_json(body)
+        return parser(body)
+
     # Try to find JSON string within triple backticks
     match = re.search(r"```(json)?(.*)```", json_string, re.DOTALL)
 
ORACLE_PATCH
