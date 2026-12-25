# Agent SDKs compared: one agent, built nine ways

*What eight agent SDKs do for you, what they leave to you, and which kind of agent each one suits.*

Draft, 24 December 2026. Code: https://github.com/alikasif/agent-foundry/tree/main/agent-sdk-compare

Agent SDKs are hard to compare from their documentation. Quickstarts show the simplest case, and feature lists mark nearly every SDK as supporting the same things. A fairer comparison is one realistic agent, built the same way in each SDK, so that the differences come from the SDKs rather than from the examples.

This post does that with a refund desk for an online shop, built nine times:
- LangGraph
- the OpenAI Agents SDK
- Google ADK
- the Claude Agent SDK
- Pydantic AI
- Microsoft Agent Framework
- AWS Strands
- Hugging Face smolagents
- no SDK at all, as a baseline

It covers:
- what an SDK replaces, and how much code that saves;
- how each SDK handles tools, MCP, sub-agents, typed output, memory and tracing;
- pausing for human approval, where the SDKs differ most;
- where things broke, and each SDK's limits, including models and languages;
- which SDK suits which kind of agent (jump to [Which SDK for which agent](#which-sdk-for-which-agent) for the short version).

One result is worth stating up front: the SDKs save less code than you might expect. The no-SDK version is 325 lines, and the eight SDK versions are between 250 and 324. The reasons to pick an SDK lie elsewhere, and most of this post is about them.

## The agent

A refund desk is a deliberately ordinary example. It's small enough to read in one sitting, and it has nearly everything a real agent needs.

A customer writes: *"Order A-17 arrived broken, I want my money back."*
- A **triage** agent looks up the order and hands the case over.
- A **refund** agent checks the policy, works out the amount and the payment method, and asks to issue the refund.

Around that simple flow sit the things that make agents hard in production:
- **Tools,** and an **MCP server** for the refund policy.
- **A typed answer,** not prose.
- **Progress updates** while the agents work.
- **A human who approves** before any money moves, possibly after the server has restarted.
- **A guardrail:** never refund more than the order total, and never echo a card number.
- **Memory** of how each customer likes to be paid.
- **Traces** of every step.
- **A model swap** with one setting.

All nine versions use the same mock orders and prompts, and they all pass the same six live scenarios. Eight run on DeepSeek. The Claude Agent SDK officially supports only Claude models, so it runs on Claude Sonnet.

## The SDK replaces the easy part

The line counts are close because the part an SDK takes off your hands is smaller than it looks. Here's the core of the hand-written agent loop from the no-SDK version, slightly trimmed:

```python
for _ in range(MAX_TURNS):
    reply = await self._ask_model(run)
    calls = [_parse_call(raw) for raw in reply.get("tool_calls") or []]
    ...
    for call in calls:
        blocked = self._blocked(call) if call.name in run.stops else None
        if call.name in run.stops and blocked is None:
            return call
        result = (
            {"error": blocked} if blocked else await self._run(call, run)
        )
        await _emit(run.on_event, run.name, f"{call.name} -> {result}")
        run.messages.append(_tool_result(call.id, result))
```

Ask the model, run the tools it wants, feed the results back, repeat. With tracing it's about forty lines. This loop is what every SDK replaces, and it's what most quickstarts show.

The rest is your code whatever you choose:
- the tools themselves;
- the prompts;
- the refund rules;
- the code that turns the agent's answer into something your application understands.

On top of that, each SDK adds a little code of its own: you adapt your types to its types and work around what it doesn't do. The savings and the additions nearly cancel out.

So code size is a weak reason to pick an SDK. A more useful question is which parts are hard to get right on your own. In this build, one part stood out, covered after the basics.

## The basics, SDK by SDK

Before the hard part, here's how the nine handled the everyday features. Vendor feature pages list most of these for every SDK. Building the same agent nine times showed how differently they behave.

| SDK | Tools | MCP | Sub-agents | Typed output | Approval and resume | Memory | Tracing |
|---|---|---|---|---|---|---|---|
| Pydantic AI | built in | built in | your code (documented) | built in | built in | yours | built in |
| LangGraph | built in | adapter broke | graph | built in | built in | built in | via LangSmith |
| OpenAI Agents SDK | built in | built in | built in | workaround | built in | yours | via a bridge |
| Google ADK | built in | built in | built in | built in | built in | built in | built in |
| Microsoft Agent Framework | built in | built in | built in | workaround | built in | hook, your store | built in |
| AWS Strands | built in | built in | built in | built in | built in | built in | built in |
| Claude Agent SDK | built in | built in | your code (approval inside a subagent failed) | built in | built in | yours | yours |
| smolagents | built in | adapter broke | built in | prompt + check | yours | yours | partly |
| No SDK | yours | yours | yours | yours | yours | yours | yours |

"Built in" means the SDK had an API for it and it worked as documented. "Yours" means I wrote it. The sections below explain the cells.

### Tools

Tools are the one thing every SDK does well. You write a typed Python function, and the SDK turns its signature and docstring into something the model can call. The differences show up in two places.

**How a tool knows who it's working for.** The refund tool needs the current customer and the ledger.
- **Pydantic AI, the OpenAI Agents SDK, LangGraph and ADK** pass a typed context into the tool in my versions, so each tool is a plain function you write once and can test on its own. Strands has a similar mechanism (invocation state on the tool context), although my version didn't use it.
- **In the Strands, Microsoft Agent Framework, smolagents and Claude Agent SDK versions,** the tools are built inside a function that captures the customer, so every run creates a fresh set. It works, but it makes tools harder to unit-test on their own.

**What the SDK demands of your function.**
- **smolagents** refuses a tool whose docstring doesn't describe every argument in an `Args:` section, and it reserves the argument name `method` (more on that later).
- **The Claude Agent SDK** has no plain Python tools at all. Every tool is an MCP tool served from inside your process, with a hand-written schema and results wrapped in content blocks:

```python
@tool("get_order", "Look up an order and its total.", {"order_id": str})
async def get_order(args: dict[str, Any]) -> dict[str, Any]:
    order = find_order(args["order_id"])
    return _text(order.model_dump() if order else {"error": "No such order."})
```

The model then knows it as `mcp__desk__get_order`, and that's the name you use in permissions and hooks. This follows from the SDK being Claude Code underneath, and Claude Code talks to tools through MCP.

### MCP

Connecting the policy server took a line or two in six of the eight SDKs. Pydantic AI, the OpenAI Agents SDK, ADK, Microsoft Agent Framework and Strands each have an MCP client object you add to the agent's tools. The Claude Agent SDK takes a plain dictionary describing the command to run.

In the other two, the adapter didn't work. LangGraph's and smolagents' MCP adapters both failed to import with version 2 of the MCP Python SDK. In both, I wrapped the official MCP client in an ordinary tool. That's fine for one tool and a chore for a server with forty.

The bigger difference was lifetime. An MCP server is a separate process, and someone has to close it. That came up in three versions, covered under what broke.

### Sub-agents

There are two quite different designs here, and a feature table hides the difference.

**The model hands off.** In ADK, the OpenAI Agents SDK, Strands and Microsoft Agent Framework, the triage agent gets a "transfer" tool, and the model decides when to use it. Setting it up is a one-liner, such as ADK's `sub_agents=[refund]` or Strands' `Swarm([triage, refund])`. It's flexible, and it also means the model can decide not to hand off. In the OpenAI Agents SDK, a triage agent that also had a typed output answered the customer itself instead of passing the case on; giving triage plain text output fixed it.

**Your code hands off.** In Pydantic AI and LangGraph, you read triage's typed answer and start the refund agent yourself: a second `run()` in Pydantic AI, a conditional edge in LangGraph's graph. Both are the documented patterns. It's predictable and easy to test, and you choose what the second agent sees. That mattered. When LangGraph's refund agent was given triage's whole transcript, it kept looking up the same order until it hit the step limit. A two-line brief fixed it.

smolagents sits in between. The refund agent becomes a tool the triage agent can call, and its answer comes back to triage as a long three-part report, which costs tokens.

The Claude Agent SDK's own way to combine agents is subagents. However, its approval pause (covered below) didn't work inside a subagent in this build: the subagent ended with no output, and the main agent stopped. The docs don't mention this case. The final version runs triage on its own and does the hand-off in code.

### Typed output

The refund agent must end with a typed decision, not a paragraph. Strands made this one setting, `structured_output_model=RefundResult`. Pydantic AI, LangGraph and ADK were nearly as simple, and so was the Claude Agent SDK on Claude.

The OpenAI Agents SDK and Microsoft Agent Framework both have a typed-output setting, and with DeepSeek neither worked.
- **The OpenAI Agents SDK's** schema was ignored, and the model answered in markdown.
- **Microsoft Agent Framework:** with a response format set, DeepSeek skipped the tools and invented the order total.

Both needed the same workaround: a "submit your answer" tool the model is forced to call. smolagents has no output schema at all. You describe the JSON in the prompt and check the final answer yourself.

"Supports structured output" often means "with the vendor's models". Even Pydantic AI, which needed no workaround, produces typed output by default through a forced tool call, and with DeepSeek only one provider allowed that. If you plan to run a cheaper or open model, test typed output first. The forced-tool workaround also has a side effect, described later.

### Memory

Every SDK can save a conversation. Remembering a fact about a customer across conversations is rarer, and the names are confusing: the OpenAI Agents SDK's "sessions" are chat history, and the Claude Agent SDK's "agent memory" belongs to the agent, not the customer.

- **ADK** needed the least code. A key starting with `user:` is kept for that user across all their sessions, and the prompt can read it directly:

```python
def remember_preference(method: Method, tool_context: ToolContext) -> str:
    """Save how this customer wants refunds paid (kept across sessions)."""
    tool_context.state["user:refund_method"] = method
    return f"saved {method}"
```

  The refund prompt ends with `{user:refund_method?}`, and that's the whole feature.
- **LangGraph** has a store you read in a prompt function.
- **Strands** has the most complete system, with stores, search and automatic injection. It also needed the most tuning (see below).
- **Microsoft Agent Framework** gives you a hook to add context, and you bring the store.
- **Pydantic AI, the OpenAI Agents SDK, smolagents and the Claude Agent SDK** left it to me: a small JSON file per customer, added to the prompt. It took 14 to 20 lines each, so the missing feature cost little here.

### Tracing

When an agent does something odd, you want to see which agent ran, which model calls it made and which tools it called. The standard is OpenTelemetry, which now has agreed names for AI spans. Two questions separated the SDKs: can I pass in my own tracer, and are the spans standard?

- **Pydantic AI** was the simplest to set up: pass in your tracer provider, get standard spans for every agent, model call and tool.
- **LangGraph** also takes your own tracer provider, but through the LangSmith client in OpenTelemetry mode, even if you never use LangSmith. My code passes it `api_key="unused"`.
- **ADK, Strands and Microsoft Agent Framework** emit standard spans, but only through the process-wide tracer. That's fine for one agent per service and awkward for several in one process. Strands also traces its memory lookups.
- **The OpenAI Agents SDK** has its own tracing system, which sends to OpenAI by default. Getting OpenTelemetry spans out took a bridge class of about 25 lines.
- **smolagents** uses OpenInference, a different naming scheme, so a standard dashboard won't recognise its spans as AI calls.
- **The Claude Agent SDK** runs each turn inside a Claude Code process. That process exports traces only to its own collector, so I built spans from the message stream myself. When something fails inside the process, the detail is in its stderr, which you need to capture.

### Everything else

- **Streaming progress** was easy everywhere: an event stream or a hook.
- **Swapping the model** took one setting in every version.
- **Offline tests:** only Pydantic AI ships a fake model that works with tools. LangGraph has one, but it can't call tools. Everywhere else you write your own.

## The hard part is pausing for a human

Anything that moves money, sends email or deletes data needs a person to say yes first. That person might answer in ten seconds or after the weekend, and by then your server has restarted. So the agent has to stop before the tool runs, save everything, and carry on later in a different process.

Without an SDK, this was easy to write and worked in every live run. It also had a bug, found only in the final code review.

When the human approved, the code wrote the refund to the ledger, then ran the model again, and only at the end saved the fact that nothing was pending any more. If anything failed in between, the saved state still said "waiting for approval". Approve again, and the customer got two refunds.

No test caught it, and no live run hit it. The fix was one line moved up:

```python
state.pending = None
# Saved before the ledger write, so a retried resume cannot refund twice.
self._save(thread_id, state)
```

This is the general problem with hand-written pause and resume. The happy path is quick to write. The failure paths, such as a crash between two writes, are easy to miss and hard to test.

This is where an SDK adds the most value. In Pydantic AI, the approval lives inside the tool, right after the check:

```python
    if error := refund_error(proposal, ledger.refunded_total(order_id)):
        raise ModelRetry(error)
    if not ctx.tool_call_approved:
        raise ApprovalRequired()
    return {"refund_id": ledger.refund(proposal)}
```

You can read the order of events straight off the page. The amount is checked first; a bad one goes back to the model to try again. Then the human is asked. Only then does money move. The run ends with a list of pending approvals, and the paused conversation is a plain object you can save anywhere. When the answer comes, you hand both back, and the tool runs again with the approval set.

The Claude Agent SDK takes a different route. A hook in front of the tool can answer "not yet":

```python
        if error := refund_error(proposal, refunded):
            return _decision("deny", error)
        if desk.approved is None:
            return _decision("defer", "waiting for a human")
```

The run stops, and Claude Code keeps the whole session on disk. To continue, even in a fresh process, you resume the session with no new prompt. The same tool call comes back through the hook, which now knows the answer. The only thing you save yourself is a session id.

LangGraph and the OpenAI Agents SDK handled it as smoothly, with a graph interrupt and a tool marked as needing approval. Strands uses a hook before any tool, but you save the interrupt id yourself to answer it after a restart. ADK asks for confirmation from inside the tool; it has no helper that lists pending approvals, and in one run the model wrote a placeholder decision before the run paused. In all of these, the SDK decides what gets saved and in what order, so you don't have to get the failure paths right on your own.

**When do your checks run?** The refund rule has to run *before* the human is asked. Otherwise someone is asked to approve a $500 refund on a $120 order, and a second check has to catch it. In most SDKs that order comes naturally. In Microsoft Agent Framework, approval is a setting on the tool, and the framework asks the human before any of your tool code runs; I found no way to run the check first:

```python
    @tool(approval_mode="always_require")
    def issue_refund(
    ...
        # Runs after the human approved: approval happens before any tool code.
        if error := refund_error(proposal, desk.ledger.refunded_total(order_id)):
            return {"error": error}
```

The ledger is still safe, but the human sees proposals your own rules would have rejected. The OpenAI Agents SDK works the same way by default, but it has a setting that runs your guardrails before the pause.

## Things break where the SDK meets everything else

Most of the SDKs broke at least once in a way their documentation hadn't warned me about. The failures cluster in one place: not in each SDK's core, but where it meets the next moving part. The MCP adapters above are one example.

**Processes nobody closed.** An MCP server is a separate process, and three versions tripped over who owns it:
- **Microsoft Agent Framework** left the connection open after a run, and the program hung on exit.
- **ADK:** my code never closed the runner, so every run left an MCP process behind. `async with Runner(...)` fixes it; the docs don't stress it.
- **Strands** offers two ways to manage the MCP client, and they clash if you mix them.

**Packaging.**
- Microsoft Agent Framework's MCP client needs a library that only its "all" extra installs.
- ADK quietly installed a version a year old, because another package's version range ruled out the current one. There was no error; the older version simply had a different API.

**Defaults that quietly undo your work.**
- **Strands** saved the customer's preference, found it, put it in the prompt, and the agent still refunded to card. By default the memory goes in only on the customer's turn. The refund method is chosen several model calls later, after it's gone.
- **The Claude Agent SDK's** background process asks for up to 128,000 output tokens per call. My provider reserved credit for all of them, so small requests started failing once my key ran low.

**Reserved names.** smolagents can't take a tool argument called `method`, because it passes a `method` of its own through the same function. Every refund failed with "got multiple values for argument 'method'". Renaming the parameter fixed it.

Each of these was quick to fix once found, but each would have caused trouble in production.

## The agent made up a refund

This failure wasn't caused by an SDK, and it applies to all of them.

The OpenAI Agents SDK version used the forced "submit your answer" tool. Forcing a tool call on every turn has a side effect: sometimes the model's first move is to submit an answer. In one run, it submitted a completed refund with a refund id it had invented. It never called the refund tool and never asked a human. The typed object looked valid.

It was caught only because the ledger records every refund id it issues, and the demo checks each "completed" answer against it. Now the submit tool refuses any refund the ledger never issued:

```python
    if not ledger.issued(result.decision.refund_id):
        return "no such refund_id: call issue_refund and wait for its refund_id"
```

An agent's report of what it did is not evidence that it did it. Check the system of record, here the ledger, before treating an action as done.

## Cost and providers

**Cost follows the model.** On DeepSeek, one full run of the six scenarios cost between $0.0020 (no SDK) and $0.0047 (ADK). The Claude version cost $0.086, roughly 20 to 40 times the DeepSeek runs, almost all of it because Sonnet costs more per token. The choice of model moves the bill far more than the choice of SDK.

**The same model isn't always the same model.** OpenRouter sends each request to one of several providers. One provider of a DeepSeek model rejected tool definitions that another accepted, and it was the only one that allowed forced tool calls. The same code passed or failed with a 400 depending on where the request landed. I ended up pinning every model to one provider. If results look random, check who is actually serving the model.

## Lock-in: models, clouds and languages

Every SDK ties you to something. These ties rarely appear in feature lists.

- **Claude Agent SDK:** officially Claude models only (through Anthropic or a cloud provider); other models through Anthropic-compatible proxies are unsupported and weren't tested here. Each turn starts a Claude Code process in the background, and there's no server to deploy behind; you host the process.
- **OpenAI Agents SDK:** other models run through the older Chat Completions interface. The hosted tools, like web search, file search and the code interpreter, work only with OpenAI models on the newer Responses API.
- **Google ADK:** other models go through a LiteLLM wrapper. The built-in Google Search and server-side code execution are Gemini features.
- **AWS Strands:** despite coming from AWS, it ran on DeepSeek natively, with no wrapper.
- **LangGraph, Pydantic AI and smolagents** are model-neutral and tied to no cloud. In exchange, they leave more for you to assemble.
- **smolagents** has one more limit worth knowing. Its best-known feature, the agent that writes and runs Python, can call the refund tool and finish in a single block of code, with no chance to stop in between. I used its plain tool-calling agent instead, so the feature smolagents is known for is the one you can't use when a human must approve.

**Language.** I built everything in Python, where all eight SDKs are at home. For other languages, the options narrow:

| SDK | Official languages |
|---|---|
| Google ADK | Python, TypeScript, Go, Java, Kotlin |
| Microsoft Agent Framework | Python, .NET (C#) |
| LangGraph | Python, TypeScript |
| OpenAI Agents SDK | Python, TypeScript (some newer features ship in Python first) |
| AWS Strands | Python, TypeScript (newer, and behind on some features) |
| Claude Agent SDK | Python, TypeScript (other languages can drive the Claude Code CLI) |
| Pydantic AI | Python only |
| smolagents | Python only |

None of the eight has an official Rust SDK. For Java or Go, ADK is the only one here with a first-party SDK, and for .NET it's Microsoft Agent Framework.

## Which SDK for which agent

No single SDK is best overall. Each fits some kinds of agent well and others poorly. The last column says whether this build exercised the case or whether the row rests on the docs.

| You're building | Start with | Why | Basis |
|---|---|---|---|
| An agent that moves money or needs sign-off | Pydantic AI, LangGraph, OpenAI Agents SDK, AWS Strands | Checks run before the human is asked, and the pause survives a restart | Built |
| A support chatbot that remembers customers | Google ADK | Saved sessions and per-user state the prompt can read, plus a built-in server | Built (state, hand-offs); docs (server) |
| A multi-agent system where the model routes | Google ADK, AWS Strands | Hand-offs are one line, and both worked first time on DeepSeek | Built |
| A multi-agent system where your code routes | LangGraph, Pydantic AI | Every route is code you can read and test; LangGraph makes it an explicit graph | Built |
| A workflow with branches, loops and retries | LangGraph; Microsoft Agent Framework on Azure | Explicit graphs, with state saved between steps | Partly built (a two-step graph); docs |
| Question answering over your documents (RAG) | LangGraph; your cloud's SDK if the index lives there | Retrieval is just a tool in every SDK. LangGraph can use LangChain's retrievers and vector-store integrations. The hosted options are tied to a cloud: OpenAI's file search, ADK's Vertex AI RAG tool, Strands' Bedrock Knowledge Bases tool | Docs |
| A coding or file-working agent | Claude Agent SDK | It is Claude Code, with its file, shell and search tools built in | Docs (the build didn't use its file tools) |
| A data-analysis agent that writes code | smolagents | Its code-writing agent is its main feature. Run it in a sandbox, and keep it away from approvals | Docs |
| An agent on a cheap or open model | Pydantic AI, LangGraph, Google ADK, AWS Strands | Typed answers worked on DeepSeek without an extra tool or prompt (with a provider that allows forced tool calls) | Built |
| An agent in a Java, Go or .NET backend | Google ADK (Java, Go); Microsoft Agent Framework (.NET) | The only first-party options in those languages | Docs |

A few notes the table can't hold:

- **Approval-heavy agents.** In Pydantic AI, the check, the approval and the action sit in one short function in the right order. Strands keeps tools clean and puts the rules in a hook. The Claude Agent SDK needs the least resume code, a session id, as long as the approval happens in a single agent. Microsoft Agent Framework asks the human before your checks run. smolagents can't resume a paused agent after a restart, so I had to replay the approval by hand.
- **Google ADK** has the most built in: sessions, per-customer memory and a server. It was also the shortest version of the nine. Close its runners.
- **LangGraph** takes more code than Pydantic AI, but every step and route is explicit, and the checkpointer saves state between steps. When you need to explain why an agent took a path, the graph shows it.
- **The OpenAI Agents SDK** has first-class hand-offs, approvals and guardrails, and is most complete on OpenAI's own models. On other models, expect the typed-output workaround.
- **Microsoft Agent Framework** offers workflows, checkpoints and middleware familiar to teams on Azure and .NET. Expect to install one dependency yourself and close MCP connections yourself.
- **The Claude Agent SDK** is Claude Code as a library. You get its tools and sessions; you also run a background process per turn, build your own traces, and tie your bill to Claude.
- **smolagents** has the fewest concepts to learn for a demo. Stop before anything needs approval or has to survive a restart.
- **No SDK** suits one agent with one loop that must be explained line by line, for example to an auditor. It's the same length as the rest, but the failure paths are yours too, as the double refund showed.

## Five questions to ask any agent SDK

To check an SDK against your own case, try these with your own model and your riskiest tool:

1. **Can it stop before a tool runs, and finish exactly once after a restart?** Kill the process while it's waiting for approval, start a new one, and approve.
2. **Can my checks run before a human is asked?**
3. **Does typed output work with the model I'll actually use?**
4. **Can I send its traces to my own tools?**
5. **What happens at the edges?** Who closes the MCP connection, what the defaults do, and what broke in the last few releases.

## How I judged, and what this doesn't tell you

**How I judged.** As I built each feature, I logged what happened in that SDK's notes. That covered:
- whether the SDK did the feature itself, helped with it, or left it to me;
- how hard it was, from 1 (worked from the docs first time) to 5 (fought it);
- every time the SDK itself crashed, hung, failed to install, or behaved in a way its docs don't describe.

The recommendations come from those notes and from six live scenarios per SDK. Rows marked "Docs" come from vendor documentation, not from this build. The code was written with a coding agent (Claude Code) under my direction and review, so the scores reflect how well each SDK's docs and errors guide a capable newcomer. Code snippets are copied from the repo, trimmed with `...` and without the feature-marker comments.

**What this doesn't tell you.**
- **It's one use case,** with one run per scenario, on one cheap model plus Claude.
- **The scores are my judgement,** though every one has a written reason in the repo.
- **The guardrail never fired live.** Every model, in every SDK, proposed the valid $120 refund on its own.
- **Versions move.** These were current in December 2026: LangGraph 1.3, OpenAI Agents SDK 0.28, Google ADK 2.17, Claude Agent SDK 0.2.204, Pydantic AI 2.83, Microsoft Agent Framework 1.29, Strands 1.70 and smolagents 1.26. Some of what broke will be fixed by the time you read this.

All nine versions, the scores, the notes and the transcripts of every live run are on GitHub: https://github.com/alikasif/agent-foundry/tree/main/agent-sdk-compare. Each SDK's `NOTES.md` lists everything that went wrong, in the order it happened.
