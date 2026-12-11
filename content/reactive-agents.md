---
title: Reactive agents - build them from short runs
description: A reactive agent answers events as they arrive. Build it from short runs, one ordinary Tactus run per event, with a named session that keeps State, conversation history and policy history. Four habits, timers as ticks, and how to run it locally, on AgentCore and on plain Lambda.
type: page
---
::band{size="hero" eyebrow="Reactive agents"}
# Reactive agents from short runs

A reactive agent answers events as they arrive: an email, a webhook, a clock tick. In Tactus you build one from **short runs**. Each event starts one run of an ordinary procedure. The run loads what the agent remembers, handles the event, saves what it should remember, and exits. Nothing stays running between events, and from the outside the series of runs behaves like one agent that has been working all day.

You do not need a long-running process, a durable function or a reactive event loop to build a reactive agent. They are separate tools for separate jobs, and [Choosing a host](/choosing-a-host/) says when each is worth having.

::button{href="#idea" label="See it in one minute" size="lg"}

:::callout{kind="note" title="Released in 0.55.0"}
Sessions, the Python host and the Lambda handler ship in Tactus 0.55.0. The commands and code on this page are the ones in the Tactus guide, and the example runs without a model when you add `--mock-all` or `--mock`. The [AgentCore](/agentcore/) and [plain Lambda](#plain-lambda) paths need an AWS account, and this site does not list them as verified on real AWS. See [all hosts](/hosts/#status).
:::

::band
## The idea in one minute {#idea}

The whole example is [`examples/87-short-run-support-agent.tac`](https://github.com/AnthusAI/Tactus/blob/develop/examples/87-short-run-support-agent.tac), and it is also chapter `08-reactive-agents` of the [examples](/examples/reactive-agents/). Imagine a small shop's support inbox answered by an agent. A customer writes about a broken order, and the agent refunds it and replies. Later the customer writes again, "did you refund my order?", and the agent should know, because it is the same agent.

Run the same procedure twice with the same session name:

```bash
tactus run examples/87-short-run-support-agent.tac --session support-desk \
  --param kind=email --param id=m-1 --param from=ada@example.org \
  --param subject="Refund please" --param body="Order A100 arrived broken." \
  --param now_epoch=1700000000

tactus run examples/87-short-run-support-agent.tac --session support-desk \
  --param kind=email --param id=m-2 --param from=ada@example.org \
  --param subject="Any news?" --param body="Did you refund my order?" \
  --param now_epoch=1700000300
```

The second run is a new process, yet the agent knows about the first email, because runs with the same `--session` share the following.

| Kept between runs of a session | How |
| --- | --- |
| `State` | Everything you `State.set` is saved when the run ends and loaded when the next run starts. |
| Each agent's conversation history | The last 100 messages per agent are saved and put back in front of the next run's messages. `--session-history-limit` changes the number. |
| Policy history | [Dogwood policy](/policy/) sees every earlier run. A rule such as "one refund per order in 24 hours" holds across runs. Events older than the longest policy window are dropped after each run, so the session stays small. |

These are **not** kept, on purpose.

| Not kept | Why |
| --- | --- |
| Lua local variables | The process is gone. Anything you want next time goes in `State`. |
| Checkpoints | Every run starts with a fresh checkpoint log, so a finished run is never replayed by the next one. A run that paused (a `Human.*` approval, `Procedure.defer`, `Procedure.await_children`) keeps its checkpoints and is resumed instead. A run that failed leaves none behind, so the retry starts clean. |
| Tool-call history within the run | `Tool.called` and friends see the current run. |

Without `--session`, `tactus run` behaves as it always has. A named session stores its data in file storage under `.tac/storage` (or `--storage-path`), so give two different agents two different session names.

::band{tone="muted"}
## What a run looks like {#run}

A short-run procedure is a normal procedure whose input describes one event. The input in the example is one email or one clock tick, and the output is the decision for the host to carry out.

```lua
Procedure {
    input = {
        kind = field.string{default = "email", description = "email, or tick for a clock tick"},
        id = field.string{default = "", description = "Event id, used to ignore redelivered events"},
        from = field.string{default = ""},
        subject = field.string{default = ""},
        body = field.string{default = ""},
        now_epoch = field.number{required = true, description = "The host's clock in seconds"}
    },
    output = {
        action = field.string{required = true},
        reply_to = field.string{required = true},
        reply_body = field.string{required = true}
    },
    function(input)
        if input.kind == "tick" then
            return handle_tick(input)
        end
        return handle_email(input)
    end
}
```

Four habits make these procedures reliable. The example follows all of them.

1. **One event in, one decision out.** The input is one event. The output says what to send, and the host sends it. This keeps delivery, retries and rate limits in the host, where you can see them. The example returns `action`, `reply_to` and `reply_body`, and never sends mail itself.
2. **Ignore events you have already handled.** Hosts deliver events at least once, so a queue may hand you the same event twice. The example remembers the last 200 event ids in `State` and returns `action = "duplicate"` for a repeat. Without this habit a customer can get two refund replies for one email.
3. **Take the time as input.** The example's `now_epoch` comes from the host, so a run is repeatable and a test can say what time it is. Do not read the clock inside the procedure.
4. **Keep `State` small.** It is saved and loaded on every run. Cap lists the way the example caps its event ids, and keep counters, flags and timestamps rather than logs.

The first habit also tells you when a short run is the wrong shape. If the agent must send three messages with a person's approval between them, one event is not one decision. See [when a single event needs durability](#durability).

## Timers and silence are ticks {#ticks}

A short run cannot wake itself. A timer is a **tick**: the host's scheduler sends an event with `kind = "tick"`, and the procedure decides what the tick means. The example raises a silence alarm when no email arrived for 15 minutes:

```lua
local function handle_tick(input)
    local last_email_epoch = State.get("last_email_epoch")
    local silence_alarm_raised = State.get("silence_alarm_raised")
    if last_email_epoch ~= nil and not silence_alarm_raised
        and input.now_epoch - last_email_epoch >= SILENCE_LIMIT_SECONDS then
        State.set("silence_alarm_raised", true)
        return { action = "alarm", reply_to = "ops@example.com", reply_body = "No email for ..." }
    end
    return { action = "idle", reply_to = "", reply_body = "" }
end
```

Send the alarm tick to the same session:

```bash
tactus run examples/87-short-run-support-agent.tac --session support-desk \
  --param kind=tick --param now_epoch=1700003600
```

In the example the last email came at 1700000300, so 3,300 seconds have passed and the run raises the alarm. A second tick right after it returns `idle`, because `silence_alarm_raised` is saved in `State`, and the next email resets it.

Send a tick every minute or so. A tick that finds nothing to do costs one very short run. The same pattern gives you a morning digest (a tick that checks whether it is past 08:00 and the digest has not gone out today), a follow-up after three days of silence, or any other rule based on the clock.

::band
## What the host supplies {#host}

A short-run agent needs three things from where it runs. Tactus supplies the first on every host. You choose the other two, and [Choosing a host](/choosing-a-host/) helps you pick.

| Need | What it means | Local | Lambda | AgentCore |
| --- | --- | --- | --- | --- |
| **Saved state** | Where State, history and policy history live between runs | File storage | A DynamoDB table | AgentCore Memory |
| **A clock** | Something that sends ticks | cron, a loop, `local_host.py watch` | EventBridge Scheduler into the queue | EventBridge Scheduler, or your own caller |
| **One event at a time** | Two events for one agent must not run together | A file lock | An SQS FIFO queue, with the session id as the message group | The runtime serializes invocations of one session |

If two runs of one session ever overlapped, they would both load the same saved state and the later save would overwrite the earlier one. Every host below prevents that. If you build your own host, build that first.

## Running locally {#local}

Run locally while you build and test, and in production when the events come from your own machine or server: a mail filter, a webhook script, a cron entry.

### From the command line

`tactus run --session` is the whole local host. Put it behind whatever delivers your events, and wrap every invocation of a session in the same `flock` so events run one at a time:

```bash
* * * * * cd /srv/desk && flock .tac/desk.lock tactus run examples/87-short-run-support-agent.tac --session support-desk --param kind=tick --param now_epoch=$(date +%s)
```

That cron line is the clock tick. A mail filter that runs the same command with `--param kind=email` and the message fields is the event source.

### From Python

For a host you write yourself, `ShortRunHost` runs one event per call, with a lock and your choice of storage:

```python
from pathlib import Path
from tactus.adapters.file_storage import FileStorage
from tactus.session import FileSessionLock, ShortRunHost

storage_directory = Path(".tac/desk")
host = ShortRunHost(
    Path("examples/87-short-run-support-agent.tac"),
    FileStorage(storage_dir=str(storage_directory)),
    FileSessionLock(storage_directory / "locks"),
)

outcome = host.handle("support-desk", {
    "kind": "email", "id": "m-1", "from": "ada@example.org",
    "subject": "Refund please", "body": "Order A100 arrived broken.",
    "now_epoch": 1700000000,
})
if outcome.completed:
    print(outcome.result["reply_body"])
```

`handle` returns a `ShortRunOutcome`: `completed`, `result` (the procedure's output), `status`, and `error` for a failure. A run that paused reports its waiting status, for example `WAITING_FOR_HUMAN`.

[`examples/short-run/local_host.py`](https://github.com/AnthusAI/Tactus/blob/develop/examples/short-run/local_host.py) is a complete small host with three commands:

```bash
python examples/short-run/local_host.py send '{"kind": "email", "id": "m-1", "from": "ada@example.org", "subject": "Refund please", "body": "Order A100 arrived broken."}'
python examples/short-run/local_host.py tick
python examples/short-run/local_host.py watch --interval 60 < events.jsonl
```

`watch` reads events from a pipe and sends a tick every minute while it is idle. Add `--mock` to try any of them without a model. The host stamps `now_epoch` for you.

::band{tone="muted"}
## Running on AWS {#aws}

### AgentCore, the default AWS host for agents {#agentcore}

AgentCore Runtime does not bill for CPU while your agent waits on a model, a session can run for up to eight hours, and it brings Memory, a Gateway and identity. That suits agent procedures, and short-run reactive agents most of all. Choose it unless your events arrive through native Lambda triggers and each run takes seconds.

One AgentCore runtime session is one agent. Deploy with the `--short-run-session` flag and every invocation of a session becomes one short run of the agent:

```bash
tactus agentcore package examples/87-short-run-support-agent.tac --output desk.zip
tactus agentcore deploy desk.zip --procedure procs/87-short-run-support-agent.tac \
    --runtime-role <role-arn> --bucket <bucket> --region us-east-2 \
    --env OPENAI_API_KEY --short-run-session
tactus agentcore invoke '{"input": {"kind": "email", "id": "m-1", "from": "ada@example.org", "subject": "Refund please", "body": "Order A100 arrived broken.", "now_epoch": 1700000000}}' --session support-desk-0000000000000000000000000001
```

The runtime session id is the agent's identity. AgentCore requires at least 33 characters, so give each agent a long, stable id. State, conversation history and policy history live in AgentCore Memory, and the runtime serializes invocations of one session. A tick is an invocation of the same session with `{"input": {"kind": "tick"}}`. The runtime adds `now_epoch` when it is missing, so any caller can send it: `tactus agentcore invoke '{"input": {"kind": "tick"}}' --session <the session id>`. A recurring schedule that makes the same invocation has not yet been run on real AWS. The roles, costs and limits are on the [AgentCore page](/agentcore/).

### Plain Lambda {#plain-lambda}

A plain Lambda function with a DynamoDB table and an SQS FIFO queue is the lightest option, with native triggers and very short cold starts. Choose it for a light event handler where messages already arrive from SQS, S3 or DynamoDB and a run takes seconds. The ready-made entry point is `tactus.session.lambda_handler.handler`:

| Piece | Setting |
| --- | --- |
| Function handler | `tactus.session.lambda_handler.handler` |
| `TACTUS_PROCEDURE_PATH` | The procedure file packaged with the function |
| `TACTUS_SESSION_TABLE` | A DynamoDB table with string keys `inbox_id` (partition) and `record_key` (sort) |
| `TACTUS_CLOCK_INPUT_NAME` | Optional. The input that receives the current time, `now_epoch` by default. Empty turns it off. |
| Event source | An SQS FIFO queue, batch size 1 to 10, with **report batch item failures** on |
| Message | `{"session_id": "support-desk", "input": {...}}`. Send it with `MessageGroupId` set to the session id. |

The queue is the one-at-a-time guarantee: SQS FIFO never delivers a second message of a group while the first is in flight. A message that fails is redelivered in order and, after the queue's retry limit, lands in the dead-letter queue. Because delivery is at least once, the procedure must ignore an event id it has handled, as the example does.

A tick is a message that EventBridge Scheduler puts on the same queue every minute, with the same `MessageGroupId`:

```json
{"session_id": "support-desk", "input": {"kind": "tick"}}
```

You can also invoke the function directly with that JSON, which is handy for a first test. For a host without a FIFO queue, `DynamoDbSessionLock` is a lease in the same table that you pass to `ShortRunHost`.

A working CDK stack for this, `TactusShortRunDesk`, with the queue, table, function and schedule, is in [AnthusAI/Tactus-examples](https://github.com/AnthusAI/Tactus-examples/tree/main/deploy/aws-cdk) under `deploy/aws-cdk/`. It runs the `08-reactive-agents` example unchanged.

In that stack the queue has content-based deduplication on, because EventBridge Scheduler cannot set a deduplication id, so each tick body carries `aws.scheduler.scheduled-time` to stay unique and not be dropped. The queue's visibility timeout is 6 minutes, so a bad message reaches the dead-letter queue about 18 minutes after it arrives, and it blocks that session until then. The function reads the model key from Secrets Manager at cold start (`TACTUS_MODEL_KEY_SECRET_ID`, set from the `openai_secret_id` context option), so the key is never stored in the function environment or the template. You need Docker running, a recent CDK CLI (`npx aws-cdk@2` always works), `cdk bootstrap`, and about ten minutes for the first deploy. When you install Tactus from a branch, pin it to a commit SHA, because Docker caches the pip layer by the requirement text. Run only one `cdk deploy` per account at a time on one machine.

The table item for a session holds the state, the saved history and the policy history, and DynamoDB limits an item to 400 KB. At the default of 100 messages per agent that is comfortable for chat-sized messages. If your agents exchange long documents, lower `saved_history_message_limit` or keep the documents out of the conversation.

::band
## Keeping a long-lived agent small {#small}

An agent that has been running for a year must not carry a year of history.

- **Conversation.** Only the newest messages are saved. Raise or lower `--session-history-limit` (or `saved_history_message_limit` in Python) to trade memory for cost. A saved history starts at a user message so a tool reply never loses its call. The model also sees only what its `message_history` filter allows, so you can limit the prompt below the saved amount.
- **State.** Yours to bound. Cap lists, store counters, and keep documents elsewhere.
- **Policy history.** Pruned after each run to the longest window in your policies. Give every temporal rule a `within` window. A policy with an unbounded temporal rule keeps its history forever, and Tactus warns.

When you want the agent to remember more than a window of messages, summarize: have a run ask the agent for a summary, store the summary in `State`, and put it in the system prompt of later runs. The summary is then explicit state that you can read, test and correct.

## What can go wrong {#wrong}

| Symptom | Cause | Fix |
| --- | --- | --- |
| The agent forgets between runs | The runs used different session names, or no `--session` | Use one name per agent everywhere |
| Two events overwrite each other | Runs overlapped | Add the lock for your host (file lock, FIFO queue, runtime session) |
| A reply goes out twice | The event was delivered twice | Ignore event ids you have handled, and make the host's send idempotent |
| A run replays an old turn | Pre-`--session` behavior: the same procedure id reuses its checkpoints | Use `--session` (or `ShortRunHost`), which gives every run fresh checkpoints |
| `State` is empty after a run on file storage | Older Tactus releases did not persist `State.set` to file storage | Use a release with sessions |
| A run is slow | The run loads a very large state or history | Lower the history limit and cap `State` |

::band{tone="muted"}
## When a single event needs durability {#durability}

Most events finish in seconds. If handling one event needs a person's approval or a long wait, that event's run can pause like any procedure: call `Human.approve`, `Procedure.defer` or `Procedure.await_children` inside the handler. The run reports a waiting status, keeps its checkpoints, and the host resumes it later. On AgentCore you resume by invoking the same session with a `resume` payload. On Lambda you run the procedure as a [durable function](/durable-lambda/), which pauses and resumes natively. Events that arrive for the same session while it is paused wait their turn behind the paused run.

For example, a refund over a limit might call `Human.approve` and wait a day for a manager. That one run pauses and costs nothing while it waits, and the agent's other events queue behind it. This is the only reason a short-run agent needs durability. Durability is about one run pausing and resuming; it is not what makes an agent reactive.

## How this differs from the other two options {#compare}

| | Short-run reactive agent (this page) | [Reactive procedure](/reactive-procedures/) | [Durable function](/durable-lambda/) |
| --- | --- | --- | --- |
| What it is | One normal run per event | One process that stays up and runs `On.event` rules | One run that can pause for days and resume with its local context |
| Between events | Nothing runs | The process waits | Not applicable |
| You write | An ordinary procedure | `Inbox`, `On.event`, `On.timer`, `On.silence`, `Outbox` | An ordinary procedure |
| Lua locals survive | No, use `State` | Yes, while the process lives | Yes |
| Best for | Most agents on most hosts | A process you run and watch yourself, with rules you want inspectable | A procedure that pauses mid-way for a person or a date |

These combine: a reactive agent built from short runs can run on Lambda, on AgentCore or locally, and a single event's run can itself be durable.

::button{href="/choosing-a-host/" label="Choosing a host"}
::button{href="/agentcore/" label="AgentCore"}
::button{href="/reactive-procedures/" label="Reactive procedures"}
::button{href="/examples/reactive-agents/" label="The example"}
