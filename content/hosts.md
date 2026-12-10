---
title: Hosts - run the same procedure anywhere
description: One .tac file runs unchanged on your machine, on plain AWS Lambda, as a Lambda durable function, or on Amazon Bedrock AgentCore, which is the default AWS host for agents. Durability and reactive agents are separate choices. A comparison of storage, policy and limits, with what is released and what is preview.
type: page
---
::band{size="hero" eyebrow="Hosts"}
# One procedure, many hosts

A Tactus procedure does not know where it runs. The same `.tac` file runs from the command line, on plain AWS Lambda, as an AWS Lambda durable function, and on Amazon Bedrock AgentCore. What changes is the **host**: where the run's saved steps live, how a waiting run is continued, how events arrive, and what the machine around it can do.

Two other choices are separate from the host, and are easy to confuse with it. **Durability** is about one run pausing and resuming, for a person's approval or a date. A **reactive agent** is one that answers events over time, and it is built from short runs, one ordinary run per event, with no process that stays alive. [Choosing a host](/choosing-a-host/) explains how the three fit together.

**On AWS, AgentCore is the default host for agent procedures.** It does not bill CPU while an agent waits on a model, a session can run for up to eight hours, and Memory, a Gateway with policy, and identity come with it. Use a Lambda durable function for workflows with long pauses, and plain Lambda for light event handlers wired to native triggers.

::button{href="#compare" label="Compare the hosts" size="lg"}
::button{href="/choosing-a-host/" label="Choosing a host" size="lg"}

::band
## What stays the same {#same}

There is no host in the procedure. No Lambda primitive, no AgentCore primitive, no AWS import and no deployment settings inside the `.tac` file. Look at the middle of the long-running example:

```lua
local approved = Human.approve({
    message = "Publish this announcement? " .. draft,
    timeout = 86400,
    default = false
})

Procedure.defer({
    key = "cooling-off",
    resume_at = input.cooling_off_until,
    reason = "wait out the cooling-off period before publishing"
})
```

On your laptop, `Human.approve` asks in the terminal. On a Lambda durable function it becomes a durable callback and the function stops costing compute until someone answers. On AgentCore the run returns `WAITING_FOR_HUMAN`, releases its compute, and continues when you invoke the session again with the answer. The procedure is identical in all three. Agents, tools, MCP servers, state and [policy](/policy/) work the same everywhere. A reactive agent built from [short runs](/reactive-agents/) uses the same file too: only the way events and clock ticks reach it changes with the host.

You can try the behaviour without a model or an AWS account:

```bash
tactus test examples/85-durable-long-running.tac --mock
```

:::callout{kind="tip" title="Tactus is not tied to AWS"}
AWS is one family of optional hosts. Base Tactus never imports anything from AWS. The Lambda and AgentCore adapters live behind the extras `tactus[aws-durable]` and `tactus[agentcore]`, and most procedures run on a plain machine, with no container at all.
:::

::band{tone="muted"}
## Host differences {#compare}

| | Local (`tactus run`) | Plain Lambda | Durable Lambda | AgentCore Runtime |
| --- | --- | --- | --- | --- |
| The same `.tac` file | Yes | Yes | Yes | Yes |
| Agents, tools, MCP, state | Yes | Yes | Yes | Yes |
| Author and operator [policy](/policy/) | Yes | Yes | Yes | Yes |
| Run length | Unlimited | 15 minutes | Pauses for days | Up to 8 hours per session |
| Best for | Building, testing, your own machines | Light event handlers with native triggers | Workflows with long pauses | Agent procedures (the default on AWS) |
| Where saved steps live | Storage backend (memory or file) | Not applicable: a plain function has no pause | The Lambda durable execution service | AgentCore Memory events |
| Policy history across pauses | Storage backend | Not applicable | Saved with each step | One Memory event per policy event, readable as an audit trail |
| `Human.*` waits for a person | Terminal, IDE or channel | Not supported | Durable callback, no compute while waiting | Run returns `WAITING_FOR_HUMAN`; you invoke the session again with the answer |
| Timeout on an answer | The handler decides | Not applicable | Callback timeout | A Scheduler schedule resumes the session and the default is used |
| `Procedure.defer` | The process waits or exits | Not supported | Durable wait, no compute | Run returns `WAITING_FOR_TIME`; a Scheduler schedule resumes it |
| `Procedure.await_children` | A callback you supply | Not supported | Durable invokes of other functions | Other runtime sessions that report back to the parent |
| [Reactive agent from short runs](/reactive-agents/) | `tactus run --session` behind cron or a mail filter | SQS FIFO into `tactus.session.lambda_handler.handler`, DynamoDB for memory | A single event's run can itself be a durable function, for one event that must pause | `deploy --short-run-session`, memory in AgentCore Memory, ticks from EventBridge Scheduler |
| [Reactive procedure](/reactive-procedures/) (the always-on option) | `tactus run --reactive` | Not applicable | One long-lived durable execution with an inbox in DynamoDB | Not yet |
| How a run starts | Command line | A trigger such as SQS, or `lambda invoke` | `lambda invoke` | `InvokeAgentRuntime` with a session id |
| Isolation | Your machine | One function instance | One function instance | One microVM per session |
| Waiting costs | Your machine | You pay for the duration of a run | No compute billed | No CPU billed while waiting on a model, and no compute once the session idles |
| Limits | None of its own | 15 minutes per run | 30,000 operations, 100 MB, 1 MB per step | 100 KB per Memory event (chunked), 100 MB per invocation, session ids of 33+ characters |

Two differences live in the host, not in your procedure:

- **AgentCore has no durable execution service under it.** Tactus replays its own saved steps from Memory, so a run whose host is lost in the middle of a step repeats that step.
- **A waiting AgentCore run holds no connection.** Each invocation returns an outcome, and the caller, a schedule or another run invokes the session again.

::band
## What is released and what is preview {#status}

These host adapters are new. This table says what is real today, so you can plan around it.

| Part | State | Where |
| --- | --- | --- |
| Local runs, policy, the Docker sandbox | Released | [Policy](/policy/), [Sandboxing](/sandboxing/) |
| Durable Lambda adapter, approvals, timed waits, children, policy across pauses | Preview. Open pull request [#145](https://github.com/AnthusAI/Tactus/pull/145). The example stack was run on real AWS in us-east-2 on 9 December 2026: deploy, invoke through the `live` alias, approval through the endpoint, the timed wait and the callback timeout. Executions that last for days have not been run. | [Durable Lambda](/durable-lambda/) |
| Reactive agents from short runs: sessions, `ShortRunHost`, the Lambda handler, `deploy --short-run-session` | Preview. New, and the example runs without a model under `--mock`. This site does not list the plain Lambda or AgentCore short-run paths as verified on real AWS. | [Reactive agents](/reactive-agents/) |
| Reactive procedures (the always-on option), local | Preview. Open pull request [#144](https://github.com/AnthusAI/Tactus/pull/144). | [Reactive procedures](/reactive-procedures/) |
| Reactive procedures on Lambda (one long-lived durable execution) | Preview. Open pull request [#146](https://github.com/AnthusAI/Tactus/pull/146); runs locally against a fake table, not yet on real AWS. | [Reactive procedures](/reactive-procedures/#lambda) |
| AgentCore adapter | Preview. Draft pull request [#148](https://github.com/AnthusAI/Tactus/pull/148). Run and torn down on real AWS in us-east-2 on 9 and 10 December 2026. | [AgentCore](/agentcore/) |

Preview means the design and the behaviour on these pages are what the pull requests implement, and details can change before they merge into a release.

::band{tone="muted"}
## Policy and the network on every host {#policy}

Tactus checks [policy](/policy/) inside the runtime, before an action happens, on every host: local, plain Lambda, durable Lambda and AgentCore. An author's `Policy` block and an operator's policy file must both allow.

On AgentCore there is one more, optional, layer. **AgentCore Policy** decides at an AgentCore Gateway, for tools reached through that Gateway. It is an extra operator layer: Tactus policy still decides first inside the runtime, and both must allow. AgentCore has no API for asking it for a decision, so it cannot cover actions that do not pass through a Gateway.

Tactus policy is a check on actions that pass through Tactus. It is **not an operating system firewall**. On AgentCore the hard network boundary is the runtime's network mode (`PUBLIC` or a VPC you control) together with the execution role's IAM permissions. The [AgentCore page](/agentcore/#controls) has a table of which layer covers which action.

::band
## Choose a host {#choose}

- **AgentCore** is the default AWS host for agent procedures. Runs spend most of their time waiting on models or tools, and AgentCore does not bill CPU during that wait. A session can last up to eight hours, and you get Memory, a Gateway with AgentCore Policy in front of your tools, and identity from the same service. It is also the natural home for a [reactive agent built from short runs](/reactive-agents/#agentcore).
- **Durable Lambda** is for workflows with long pauses: a procedure that waits two days for a person's approval and then waits out a cooling-off period, with no compute billed while it waits. Choose it when you want the service to own durability and replay, or when your tools already run as Lambda functions.
- **Plain Lambda** is for lightweight event handlers with native triggers (SQS, S3, DynamoDB) and very short cold starts, where each run takes seconds. See [reactive agents on plain Lambda](/reactive-agents/#plain-lambda).
- **Local** while you build and test, and in production when your own machine is the right place. No cloud account needed.

Whether an agent reacts to events over time is a separate question from the host. Build a reactive agent from [short runs](/reactive-agents/) first. The always-on [reactive procedure](/reactive-procedures/) is an option for a process you run and watch yourself. [Choosing a host](/choosing-a-host/) has the full comparison and a decision path.

::button{href="/choosing-a-host/" label="Choosing a host"}
::button{href="/reactive-agents/" label="Reactive agents"}
::button{href="/agentcore/" label="AgentCore"}
::button{href="/durable-lambda/" label="Durable Lambda"}
::button{href="/reactive-procedures/" label="Reactive procedures"}
