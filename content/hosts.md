---
title: Hosts - run the same procedure anywhere
description: One .tac file runs unchanged on your machine, as an AWS Lambda durable function, or on Amazon Bedrock AgentCore. Only the host adapter differs. A comparison of durability, events, storage, policy and limits, with what is released and what is preview.
type: page
---
::band{size="hero" eyebrow="Hosts"}
# One procedure, many hosts

A Tactus procedure does not know where it runs. The same `.tac` file runs from the command line, as an AWS Lambda durable function, and on Amazon Bedrock AgentCore. What changes is the **host**: where the run's saved steps live, how a waiting run is continued, how events arrive, and what the machine around it can do.

::button{href="#compare" label="Compare the hosts" size="lg"}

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

On your laptop, `Human.approve` asks in the terminal. On Lambda it becomes a durable callback and the function stops costing compute until someone answers. On AgentCore the run returns `WAITING_FOR_HUMAN`, releases its compute, and continues when you invoke the session again with the answer. The procedure is identical in all three. Agents, tools, MCP servers, state and [policy](/policy/) work the same everywhere.

You can try the behaviour without a model or an AWS account:

```bash
tactus test examples/85-durable-long-running.tac --mock
```

:::callout{kind="tip" title="Tactus is not tied to AWS"}
AWS is one family of optional hosts. Base Tactus never imports anything from AWS. The Lambda and AgentCore adapters live behind the extras `tactus[aws-durable]` and `tactus[agentcore]`, and most procedures run on a plain machine, with no container at all.
:::

::band{tone="muted"}
## Host differences {#compare}

| | Local (`tactus run`) | Durable Lambda | AgentCore Runtime |
| --- | --- | --- | --- |
| The same `.tac` file | Yes | Yes | Yes |
| Agents, tools, MCP, state | Yes | Yes | Yes |
| Author and operator [policy](/policy/) | Yes | Yes | Yes |
| Where saved steps live | Storage backend (memory or file) | The Lambda durable execution service | AgentCore Memory events |
| Policy history across pauses | Storage backend | Saved with each step | One Memory event per policy event, readable as an audit trail |
| `Human.*` waits for a person | Terminal, IDE or channel | Durable callback, no compute while waiting | Run returns `WAITING_FOR_HUMAN`; you invoke the session again with the answer |
| Timeout on an answer | The handler decides | Callback timeout | A Scheduler schedule resumes the session and the default is used |
| `Procedure.defer` | The process waits or exits | Durable wait, no compute | Run returns `WAITING_FOR_TIME`; a Scheduler schedule resumes it |
| `Procedure.await_children` | A callback you supply | Durable invokes of other functions | Other runtime sessions that report back to the parent |
| [Reactive procedures](/reactive-procedures/) (events) | `tactus run --reactive` | One long-lived durable execution with an inbox in DynamoDB | Not yet |
| How a run starts | Command line | `lambda invoke` | `InvokeAgentRuntime` with a session id |
| Isolation | Your machine | One function instance | One microVM per session |
| Waiting costs | Your machine | No compute billed | No compute billed once the session idles |
| Limits | None of its own | 30,000 operations, 100 MB, 1 MB per step | 100 KB per Memory event (chunked), 100 MB per invocation, session ids of 33+ characters |

Two differences live in the host, not in your procedure:

- **AgentCore has no durable execution service under it.** Tactus replays its own saved steps from Memory, so a run whose host is lost in the middle of a step repeats that step.
- **A waiting AgentCore run holds no connection.** Each invocation returns an outcome, and the caller, a schedule or another run invokes the session again.

::band
## What is released and what is preview {#status}

These host adapters are new. This table says what is real today, so you can plan around it.

| Part | State | Where |
| --- | --- | --- |
| Local runs, policy, the Docker sandbox | Released | [Policy](/policy/), [Sandboxing](/sandboxing/) |
| Durable Lambda adapter, approvals, timed waits, children, policy across pauses | Preview. Built and tested locally under the SDK's test runner; open pull request [#145](https://github.com/AnthusAI/Tactus/pull/145). The example stack has not been deployed to a real AWS account yet. | [Durable Lambda](/durable-lambda/) |
| Reactive (event-driven) procedures, local | Preview. Open pull request [#144](https://github.com/AnthusAI/Tactus/pull/144). | [Reactive procedures](/reactive-procedures/) |
| Reactive procedures on Lambda | Preview. Open pull request [#146](https://github.com/AnthusAI/Tactus/pull/146); runs locally against a fake table, not yet on real AWS. | [Reactive procedures](/reactive-procedures/#lambda) |
| AgentCore adapter | Preview. Draft pull request [#148](https://github.com/AnthusAI/Tactus/pull/148). Run and torn down on real AWS in us-east-2 on 9 and 10 December 2026. | [AgentCore](/agentcore/) |

Preview means the design and the behaviour on these pages are what the pull requests implement, and details can change before they merge into a release.

::band{tone="muted"}
## Policy and the network on every host {#policy}

Tactus checks [policy](/policy/) inside the runtime, before an action happens, on every host: local, Lambda and AgentCore. An author's `Policy` block and an operator's policy file must both allow.

On AgentCore there is one more, optional, layer. **AgentCore Policy** decides at an AgentCore Gateway, for tools reached through that Gateway. It is an extra operator layer: Tactus policy still decides first inside the runtime, and both must allow. AgentCore has no API for asking it for a decision, so it cannot cover actions that do not pass through a Gateway.

Tactus policy is a check on actions that pass through Tactus. It is **not an operating system firewall**. On AgentCore the hard network boundary is the runtime's network mode (`PUBLIC` or a VPC you control) together with the execution role's IAM permissions. The [AgentCore page](/agentcore/#controls) has a table of which layer covers which action.

::band
## Choose a host {#choose}

- **Local** while you build, test and for most production procedures. No cloud account needed.
- **Durable Lambda** when runs are short or CPU-bound, when you want the service to own durability and replay, or when your tools already run as Lambda functions. A run that waits a day for a person costs close to nothing.
- **AgentCore** when runs spend most of their time waiting on models or tools, when you want a managed per-session sandbox, a Gateway with AgentCore Policy in front of your tools, or Memory and identity from the same service.

::button{href="/durable-lambda/" label="Durable Lambda"}
::button{href="/agentcore/" label="AgentCore"}
::button{href="/reactive-procedures/" label="Reactive procedures"}
