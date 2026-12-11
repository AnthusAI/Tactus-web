---
title: AgentCore - run a procedure on Amazon Bedrock AgentCore
description: Run the same .tac procedure on Amazon Bedrock AgentCore Runtime with saved steps in AgentCore Memory. Package, deploy, invoke and resume, how waiting runs continue, which controls each layer covers, and what was verified on real AWS.
type: page
---
::band{size="hero" eyebrow="Host: Amazon Bedrock AgentCore"}
# Run a procedure on Amazon Bedrock AgentCore

A Tactus procedure can run on [AgentCore Runtime](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/agents-tools-runtime.html) with no change to the `.tac` file. Each runtime session is one run. Its saved steps and policy history live in [AgentCore Memory](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/memory.html), so a run that waits for a person, a timer or other runs can release its compute and continue later.

**AgentCore is the default AWS host for agent procedures.** Agents spend most of their time waiting on a model or a tool, and AgentCore does not bill CPU during that wait. A session can run for up to eight hours, and Memory, a Gateway with policy, and identity come with the service. It also suits [reactive agents built from short runs](/reactive-agents/), where each invocation of a session is one run. Use a [durable function](/durable-lambda/) for workflows with long pauses, and plain Lambda for light event handlers with native triggers. See [Choosing a host](/choosing-a-host/).

::button{href="#deploy" label="Deploy it" size="lg"}

:::callout{kind="note" title="Released in 0.55.0"}
The AgentCore adapter ships in Tactus 0.55.0 as `tactus[agentcore]`. It was run on real AWS (us-east-2, December 2026) and everything it created was torn down. Details are under [what was verified](#verified). It is optional: base Tactus never imports it.
:::

::band
## The same procedure, a different host {#same}

The example [`85-durable-long-running.tac`](https://github.com/AnthusAI/Tactus/blob/main/examples/85-durable-long-running.tac) runs on your machine, on [durable Lambda](/durable-lambda/) and here. On AgentCore a wait does not hold a connection. The run returns an outcome and you, a schedule or another run invokes the session again. See [the host comparison](/hosts/#compare).

## Deploy {#deploy}

The runtime is a direct-code deployment: a zip of Tactus and your procedure, no container. You need a bucket for the code (`deploy` does not create it), an execution role for the runtime and, only if the procedure defers or puts timeouts on `Human.*`, a scheduler role. The roles are least-privilege policies, each permission tested by removing it, in [`docs/agentcore-iam/`](https://github.com/AnthusAI/Tactus/tree/main/docs/agentcore-iam).

The runtime role in short: its trust policy lets the service principal `bedrock-agentcore.amazonaws.com` assume it, limited by `aws:SourceAccount` (your account) and `aws:SourceArn` like `arn:aws:bedrock-agentcore:<region>:<account>:runtime/tactus_agentcore_*`. Its permissions are CloudWatch Logs writes, `bedrock-agentcore:CreateEvent` and `ListEvents` on the memory, `scheduler:CreateSchedule` and `iam:PassRole` on the scheduler role (only for timers), and `bedrock-agentcore:InvokeAgentRuntime` on its own runtimes. The JSON files in that folder are the exact documents.

```bash
pip install "tactus[agentcore]>=0.55.0"

tactus agentcore package examples/85-durable-long-running.tac --arch arm64 -o app.zip

tactus agentcore deploy app.zip \
  --procedure procs/85-durable-long-running.tac \
  --runtime-role arn:aws:iam::123456789012:role/tactus-agentcore-runtime-execution \
  --scheduler-role arn:aws:iam::123456789012:role/tactus-agentcore-scheduler \
  --bucket my-tactus-agentcore-code --region us-east-2 \
  --arch arm64 --env OPENAI_API_KEY

tactus agentcore invoke '{"input": {"topic": "the 2.0 release"}}'
tactus agentcore destroy
```

| Command | What it does |
| --- | --- |
| `package` | Installs Tactus and its dependencies as wheels for the chosen architecture into a zip, adds your procedure under `procs/` and a `main.py`. About 90 to 100 MB. Nothing is compiled on your machine. |
| `deploy` | Uploads the zip, creates an AgentCore Memory resource and the runtime, and waits until it is ready, which takes about eight minutes (the last measured deployment took 8.5). Everything is named `tactus_agentcore_...` and tagged `purpose=tactus-agentcore`. The names cannot be changed, so find your resources by that tag. A failed deploy deletes what it created. |
| `update` | Uploads a new zip and points the existing runtime at it, keeping its memory, role and environment. Use it to change the procedure or add a `Policy` block. Sessions that are already warm keep the old code, see the warning below. |
| `stop-session` | Ends a running session (`--session <id>`) so its next invocation starts on the current code. Run it for each active session after `update`. |
| `invoke` | Sends a payload and prints the outcome. A new session id is made unless you pass `--session`. |
| `logs` | Prints the runtime's CloudWatch lines from the last `--since` minutes. `--policy` keeps only `[POLICY]` lines (denials and warnings) and `--session` keeps one session. |
| `policy-history` | Prints a session's policy history from AgentCore Memory, oldest first. `--denied` keeps only denials. |
| `destroy` | Deletes the runtime, memory and uploaded code. Safe to run twice: the second run finds no record file and reports that there is nothing to delete. The runtime's CloudWatch log groups are kept, so delete them yourself if you do not want them. |

`--arch` is `arm64` (the default, about 15% cheaper per hour) or `x86_64`; it cannot change after the runtime is created. `--env NAME` copies a variable such as a model key from your shell into the runtime without printing it or writing it to the deployment record. The runtime's code directory is read-only, so a procedure that writes files must write under `/tmp`.

:::callout{kind="warning" title="A warm session keeps its old code and old policy"}
After `tactus agentcore update`, a session that is still warm (up to the runtime's idle timeout, 15 minutes by default) keeps running the old code and the old policy. In testing on AWS, a $250 refund went through on a warm session after the cap was tightened. Run `tactus agentcore stop-session --session <id>` for every active session after an update. A session's state, conversation and policy history are in AgentCore Memory, so stopping it loses nothing.
:::

:::callout{kind="note" title="Names that matter"}
A session's memory is keyed by the procedure file name and the session id (`<file name>-<session id>`), so renaming the `.tac` file starts every session with empty memory. To keep the model key out of the runtime's configuration, store it in Secrets Manager and pass `--env TACTUS_MODEL_KEY_SECRET_ID` instead of `--env OPENAI_API_KEY`; the runtime role then needs `secretsmanager:GetSecretValue`. This option arrives in the release after 0.55.0.
:::

Add `--short-run-session` to `deploy` to run a reactive agent from short runs. Every invocation of a runtime session then becomes one short run, and the session keeps its `State`, conversation history and policy history between invocations in AgentCore Memory. It sets `TACTUS_SHORT_RUN_SESSION=true` in the runtime's environment, and `TACTUS_SAVED_HISTORY_MESSAGE_LIMIT` (default 100) bounds the saved messages per agent. The runtime session id is the agent's identity, so give each agent a long, stable id. The runtime also stamps the current time, in seconds, into the procedure input named by `TACTUS_CLOCK_INPUT_NAME` (default `now_epoch`) when an invocation does not carry one, so a scheduled tick needs no clock of its own. A tick is `tactus agentcore invoke '{"input": {"kind": "tick"}}' --session <id>`. In Memory the session is stored as `<procedure file name without .tac>-<runtime session id>`. The walk-through, with the example and the clock ticks, is [Reactive agents from short runs](/reactive-agents/#agentcore).

## Invoke and resume {#invoke}

The invocation payload is JSON, and every key is optional:

```json
{
  "input": {"topic": "the 2.0 release"},
  "resume": []
}
```

The `runtimeSessionId` is the run: use a new id (a UUID, since AgentCore wants at least 33 characters) for a new run and the same id to continue one. Every invocation returns one outcome:

| `status` | Meaning |
| --- | --- |
| `COMPLETED` | The procedure finished. `result` holds its output. |
| `FAILED` | The procedure raised. `error` says why. This is an HTTP 200 outcome, so you can tell a procedure failure from an infrastructure failure. |
| `WAITING_FOR_HUMAN` | A `Human.*` call is waiting. `request` has `request_id`, `message`, `options`, `timeout_seconds` and `expires_at`. |
| `WAITING_FOR_TIME` | A `Procedure.defer` is waiting. `resume_at`, `continuation_key` and `reason` say until when. |
| `WAITING_FOR_CHILDREN` | A `Procedure.await_children` is waiting on the listed children. |

To continue a waiting run, invoke the same session with a `resume` list. The run replays its saved steps and continues from the first step that has no result:

```bash
tactus agentcore invoke --session <the same session id> \
  '{"resume": [{"kind": "human_response", "request_id": "<request_id>", "value": true}]}'
```

| Event | Use it to |
| --- | --- |
| `{"kind": "human_response", "request_id": ..., "value": ...}` | Answer the `Human.*` call named by `request.request_id`. |
| `{"kind": "child_result", "id": ..., "status": "succeeded" or "failed", ...}` | Report a child's result. Children do this themselves. |
| `"resume": []` | Replay with no new information, for a timer that came due or a timeout that passed. |

**Timers and timeouts need no caller.** If the runtime has its own ARN and the scheduler role in its environment (`deploy` sets both), a run that returns `WAITING_FOR_TIME`, or `WAITING_FOR_HUMAN` with a timeout, creates a one-time EventBridge Scheduler schedule that invokes the session with `{"resume": []}` at that time and then deletes itself. On the timeout path the `default` you gave `Human.*` is used.

**Children are other sessions.**

```lua
local wait = Procedure.await_children({
    mode = "all",
    children = {
        {id = "alpha", payload = {count = 3}},
        {id = "beta", payload = {count = 4}},
    },
})
```

Each child is another runtime session, on this runtime or on one named by `runtime_arn`. It starts, returns `ACCEPTED` at once, keeps working in the background, and invokes the parent with a `child_result` when it finishes. A wait covers at most 20 children, nested at most 3 deep.

::band{tone="muted"}
## Which controls each layer covers {#controls}

Tactus checks [policy](/policy/) inside the runtime, before an action happens, wherever it runs. **AgentCore Policy** decides at an AgentCore Gateway. They answer different questions, and both can apply to one run: **both must allow**.

| Control | Tactus policy (in the runtime) | AgentCore Policy (at a Gateway) | AgentCore network mode |
| --- | --- | --- | --- |
| An agent's tool call | Yes | Only when the tool is reached through a Gateway | No |
| An MCP tool call | Yes | Yes, when the MCP server is a Gateway target | No |
| A model call | Yes | No | No |
| A sub-procedure call | Yes | No | No |
| A question to a person | Yes | No | No |
| Files through Tactus (`File.*`, `tactus.io`) | Yes | No | No |
| Rules over what already happened in the run | Yes, for the whole run, across pauses | Yes, within one policy session of at most 24 hours | No |
| Whether the host can reach the network at all | No | No | Yes: `PUBLIC`, or a VPC you control |
| Code that goes around Tactus (raw sockets, Python run from Lua) | Not blocked | Not blocked | Network only |

:::callout{kind="warning" title="Tactus policy is not an operating system firewall"}
It checks actions that pass through Tactus. The hard boundary on AgentCore is the runtime's network mode and the execution role's IAM permissions.
:::

To put AgentCore Policy in front of a procedure's tools, run those tools behind a Gateway and give the procedure the Gateway as an MCP server. AgentCore Policy then decides on every call outside the procedure, and Tactus policy still decides first inside it. AgentCore has no API for asking it for a decision, so Tactus cannot consult it for actions that do not pass through a Gateway.

## What was verified on real AWS {#verified}

All in one account in us-east-2, through the least-privilege deployer role, with everything deleted afterwards.

| Behaviour | Result |
| --- | --- |
| `package` and `deploy`, Arm64 and x86_64 | Both worked; `platform.machine()` reported `aarch64` and `x86_64`. |
| Invoke twice on one session | `COMPLETED`; the second call replays from Memory. |
| Cold start | About 3 to 5 seconds for a runtime that only sums numbers. About 20 seconds on the first call with a real model client, nearly all start-up and imports; the model call itself took about 2 seconds. |
| `Human.approve` | `WAITING_FOR_HUMAN`, then a `human_response` resume completed the run. |
| Approval timeout and `Procedure.defer` | The runtime created a Scheduler schedule, it fired by itself, and the run completed. |
| `Procedure.await_children` | A parent and two children as three sessions; both reported back. |
| A real model call (`gpt-6-luna`) | Answered, and the agent turn was replayed from its checkpoint with no second model call. |
| A `Policy` forbidding `File.write` | Denied with `Denied by policy`. The same procedure without the policy wrote the file. |
| Lua `io`, `os.execute`, `require("socket")` | Not available. |
| The runtime role reading another memory | Denied by IAM. |

**Not verified yet:** a session busy for more than 15 minutes (`/ping` handling), what the AgentCore Policy decision log contains, what a session receives under the IAM agent identity preview, a real bill, a recurring schedule that sends ticks to a `--short-run-session` agent, and always-on [reactive procedures](/reactive-procedures/) on AgentCore. A run whose host is lost mid-step repeats that step.

## Limits {#limits}

| Limit | Value |
| --- | --- |
| One Memory JSON event | 102,400 bytes; bigger snapshots are split into chunks |
| Memory event lifetime | 7 to 365 days, chosen when the memory is created. A run that waits longer loses its saved steps. |
| One invocation payload | 100 MB |
| Session id | At least 33 characters |
| Resume schedule | Created at least about a minute ahead; fires within about 15 seconds |

Every saved step writes a snapshot, so Memory events grow with the number of steps. Compression keeps a typical snapshot to one chunk.

## Lambda or AgentCore? {#choose}

AgentCore bills per second from when the session is ready, does not bill CPU while it waits on I/O such as a model call, and reclaims memory after 120 seconds idle. Lambda bills the whole duration of a running step, and durable functions add a charge per operation. For a ten-minute run with 30 seconds of CPU and the rest spent waiting on a model, with 2 GB on Arm64, the arithmetic at us-east-1 rates read on 9 December 2026 comes to about $0.0067 on AgentCore against about $0.016 on durable Lambda. That is an illustration, not a measured bill; check the [AgentCore](https://aws.amazon.com/bedrock/agentcore/pricing/) and [Lambda](https://aws.amazon.com/lambda/pricing/) pricing pages before you budget. A run that waits a day for a person costs close to nothing on either.

See [Choosing a host](/choosing-a-host/) for the decision path, [Reactive agents from short runs](/reactive-agents/) for building an event-driven agent on AgentCore, and [all hosts compared](/hosts/).
