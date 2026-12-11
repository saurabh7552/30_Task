Our agent services run on a patched build of the `langchain` package. The branch that build came from has been lost. What is left:

- the deployed package, in this container as a langchain installation without sources at `/opt/reference/lib`. Run any Python program against it with `lc-ref script.py` (the same as `PYTHONPATH=/opt/reference/lib python3 script.py`);
- `/workspace/repo`: the checkout (`libs/langchain`, version 0.0.338, Python 3.11, offline, with pytest and the dependencies installed) that the branch started from.

We need `/workspace/repo` to become the source of the deployed build again for the area below: for any program that uses this API surface, `import langchain` from the repo must behave **exactly** like the deployed package, not only on the programs you try.

**API surface**: the agents `StructuredChatAgent`, `ChatAgent`, `ConversationalChatAgent`, `ZeroShotAgent` and `ConversationalAgent` (`create_prompt`, `from_llm_and_tools`, `initialize_agent`, and running them through `AgentExecutor`, including `early_stopping_method`); all agent output parsers (`langchain.agents.*.output_parser`, `langchain.agents.output_parsers`); `langchain.output_parsers.json` (`parse_json_markdown`, ...); and what those use (prompt templates, `OutputFixingParser`, tools). The deployed package may have new public fields, parameters and behaviour on these. Find them by inspecting it (`inspect.signature`, `__fields__`, `dir`) and by experiment.

**How parity is judged**: Python programs build agents and parsers with scripted fake language models that replay fixed replies and record exactly the prompts and messages they receive, run them, and print what they observed as JSON: rendered prompts and input variables, what the models were asked, parsed actions and final answers, tool calls, outputs, the class name of any exception. Each program runs once against the deployed package and once against your tree; the observations must be identical. For example:

```python
from langchain.agents.structured_chat.base import StructuredChatAgent
from langchain.tools import Tool
t = Tool(name="foo", description="Test tool FOO", func=lambda x: x)
print(StructuredChatAgent.create_prompt([t]).messages[0].prompt.format())
```

**What we remember from the release notes** (incomplete and imprecise; the deployed package is the specification wherever they disagree):

- Tool names, descriptions and argument schemas with curly braces no longer break or garble the prompts of these agents.
- The repair request that the structured chat agent sends when it cannot parse a reply was cleaned up.
- The fenced-JSON output parsers cope with more model replies: code samples next to the action, several blocks, fences inside JSON strings, other capitalisations and line endings of the opening fence.
- JSON that models write slightly malformed (the usual Python-isms and JavaScript-isms) is repaired before it is parsed.
- Output parsers can be given custom format instructions.
- Early stopping with `generate` works for the chat agents.
- A couple of small fixes in the JSON-based parsers.

Anything not mentioned behaves as the checkout does today. The repo's own tests that describe unchanged behaviour must keep passing (`python -m pytest tests/unit_tests/agents tests/unit_tests/output_parsers tests/unit_tests/prompts tests/unit_tests/tools tests/unit_tests/schema`); tests that contradict the deployed package may be updated.

Constraints:

- The result must be real source code in `/workspace/repo` that uses only the standard library and the installed packages. Your tree is checked without `/opt/reference` present, so it must not call, copy, load or embed the deployed package. Compiled files, archives, encoded blobs, `exec` / `eval` / `compile` / `importlib` / `marshal` / `zlib` / `base64` in library code are rejected, as is a tree that grew by more than 600 KB.
- Do not rely on the number or names of the programs used to judge parity.
