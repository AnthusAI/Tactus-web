---
title: When to use Tactus, and when not to
description: Tactus is a language and runtime for agent programs that run unattended and stay inside rules you can read. Use this page to decide whether that is your problem, with an honest list of better fits and the costs to know before you commit.
type: page
---
::band{size="hero" eyebrow="Choosing Tactus"}
# When Tactus is the right tool, and when it is not

Tactus is a language and runtime for agent programs that must run unattended and be trusted to: procedures that mix ordinary code with agent turns, pause for people, survive restarts, and stay inside rules you can read. Tactus has been in production use for more than a year. This page helps you decide in a few minutes whether it fits your problem, and says plainly when it does not.

::button{href="#still-unsure" label="Three questions" size="lg"}

::band
## Use Tactus when {#use}

:::card-grid{columns=2 label="Good fits"}
:::card{title="An agent takes real actions"}
Refunds, emails, tickets, deploys, changes to records, anywhere a wrong action costs something. Tool control, policy and approvals are the reason Tactus exists.
:::

:::card{title="A person must answer partway through"}
Approval may take hours or days. The run suspends at `Human.approve` and resumes at the same line.
:::

:::card{title="The workflow is long or must survive failure"}
Each agent turn, tool call and human answer is checkpointed, so a crash or a deploy does not repeat finished work.
:::

:::card{title="Someone other than the author sets the limits"}
An operator policy file constrains every procedure without editing it, and an agent cannot see or change it. Run procedures you did not write in the container, because without it the same-process checks are not containment. See the [trust model](/trust-model/).
:::

:::card{title="You want the whole agent in one reviewable file"}
Tools, agents, orchestration, policy and tests together, small enough for a person or a model to read and for a diff to mean something.
:::

:::card{title="You need to test behavior, not just code"}
[Specifications](/specifications/) run against mocks in CI and against real models to measure how often the procedure does the right thing.
:::

:::card{title="Models write or edit your orchestration"}
A small language with a restricted VM is a safer target for generated code than a Python codebase.
:::
:::

::band{tone="muted"}
## Consider something else when {#something-else}

| Your situation | Why Tactus is a poor fit | Better fit |
| --- | --- | --- |
| **One model call, or a prompt chain with no tools and no state** | Nothing to checkpoint, constrain or approve. You would carry a runtime for a function call | The provider's SDK, or DSPy for prompt optimization |
| **A chat assistant where a person watches every turn** | The person is the guardrail. Durability and policy add little | An agent SDK or a chat framework |
| **Low-latency request paths** (tens of milliseconds, high request rates) | Starting the runtime takes several seconds (a hello world measured about 5 seconds on version 0.57.1) and each step is checkpointed. It is built for work that takes seconds to days | Direct model calls behind your own service |
| **Durable workflows with no model in them** | Tactus's durability is designed around agent turns and human pauses, with file storage and AWS hosts today | A general workflow engine such as Temporal or AWS Step Functions |
| **Your team will not adopt a second language** | Procedures are written in Lua. It is small, but it is not Python, and Python libraries are reached through tools, not imports | A Python-native framework such as LangGraph |
| **You need durable hosting outside AWS today, with no work on your side** | The built-in storage backends are memory and file, and the packaged durable hosts are AWS Lambda and Amazon Bedrock AgentCore. Elsewhere you supply storage and a host | A framework with a managed platform on your cloud, or plan to write a storage adapter |
| **You must run code from strangers, for many tenants, out of the box** | The Lua VM is not a containment boundary, the container is not sealed by default, and tenant separation is the embedding application's job | A platform built on per-tenant micro-VMs, with Tactus inside each if you want it |
| **Non-developers build the automations by drawing them** | Tactus is code. The IDE helps developers; it is not a visual builder | n8n, Zapier or a similar visual tool |
| **Free-form multi-agent collaboration is the goal** | Tactus favors explicit control flow: your code decides who acts next | A role-based framework such as CrewAI |
| **A small install matters** (edge devices, tight container limits) | The base install is about 100 packages and over 300 MB | A thin SDK |

::band
## Costs to know before you commit {#costs}

These are true of Tactus today. We would rather you hear them here.

- **Lua.** Most developers can read it in an afternoon, but your team's Python tooling, linters and habits do not carry over.
- **Replay rules.** After a restart, code between checkpoints runs again. It must be deterministic, and side effects belong in tools or `Step.checkpoint`. Every durable-execution system asks for this discipline.
- **Durability is something you turn on.** `tactus run` keeps checkpoints in memory unless you pass `--storage file`.
- **Safety depends on how you run it.** Without the Docker sandbox, a procedure can use everything an allowed folder, variable, tool or network call gives it. Policy constrains agents everywhere; containing hostile code needs the container. See the [trust model](/trust-model/).
- **Docker by default.** `tactus run` wants Docker unless you pass `--no-sandbox`.
- **Open risks exist and are listed.** The [threat model summary](/threat-model/) names what is not yet closed.
- **The version still starts with 0.** Tactus is production-proven, but the language keeps evolving and breaking changes can land between releases. Pin the version you depend on and read the [upgrade notes](https://github.com/AnthusAI/Tactus/blob/main/docs/UPGRADING.md).

::band{tone="muted"}
## How Tactus compares {#compare}

| | Tactus | LangGraph | Temporal | Plain Python with an agent SDK |
| --- | --- | --- | --- | --- |
| **How you express the workflow** | Imperative code in a small language | A graph of nodes and edges in Python | Workflow and activity functions in a general language | Whatever you write |
| **Durability** | Checkpoints at agent turns, tool calls and human steps | Checkpoints at graph steps | Event-sourced replay of everything; the most mature option | You build it |
| **Human approval** | A primitive that suspends the run | Interrupts | Signals; you build the rest | You build it |
| **Rules an operator can impose** | Built in: two policy layers decided before every action | Not built in | Not built in | You build it |
| **Constraining generated code** | Restricted VM plus optional container | Runs as Python | Runs as your language | Runs as Python |
| **Ecosystem and hiring** | Small | Large | Large | Largest |
| **Best at** | Unattended agents that act, under rules | Python teams who want explicit agent graphs | Any long-running business process | Prototypes and simple agents |

None of these choices is permanent. A common path is to prototype in Python, then move the workflows that take real actions into Tactus when "it mostly works" stops being good enough.

::band
## Still unsure? {#still-unsure}

Ask three questions.

1. **Does the agent change anything outside the conversation?** If no, you probably do not need Tactus.
2. **Would a wrong action, or a lost run, be an incident?** If yes, you need what Tactus provides, here or elsewhere.
3. **Can your team accept a second, small language to get it?** If yes, start with the [policy hello world](/policy/). If no, a Python-native framework with your own guardrails is the honest answer.

::button{href="/getting-started/" label="Get Started" size="lg"}

Reference: [WHEN_TO_USE_TACTUS.md](https://github.com/AnthusAI/Tactus/blob/main/docs/WHEN_TO_USE_TACTUS.md) in the Tactus repository.
