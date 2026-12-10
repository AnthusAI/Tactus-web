---
title: Reactive procedures - the always-on option for event-driven agents
description: Most reactive agents are better built from short runs. A reactive procedure is the other option, one process that stays running and runs On.event, On.timer and On.silence rules through a paced, policy-checked outbox. Run it locally or as one long-lived Lambda durable execution.
type: page
---
::band{size="hero" eyebrow="The always-on option"}
# Reactive procedures

:::callout{kind="note" title="Most reactive agents are better built from short runs"}
A reactive agent can be built from short runs: one ordinary run per event, sharing a saved session. That needs no process that stays up, works on every host and is the recommended design. See [Reactive agents from short runs](/reactive-agents/). This page covers the always-on option, a **reactive procedure**: one process that stays up and runs `On.event`, `On.timer` and `On.silence` rules. Choose it when you run and watch the process yourself, or when you want rules that can be inspected, dry-run and tested without a model. [Choosing a host](/choosing-a-host/) compares the options.
:::

A normal procedure runs once, returns, and exits. A **reactive procedure** stays running. It waits for events (an email arrives, a webhook fires, a clock reaches 08:00), decides which of its rules the event matches, runs that rule's handler, and goes back to waiting. Replies leave through an outbox that paces them and asks the [policy](/policy/) before every send. It suits an agent that works a support inbox for months.

::button{href="#example" label="See a whole one" size="lg"}

:::callout{kind="warning" title="Preview"}
Reactive procedures are in open pull request [#144](https://github.com/AnthusAI/Tactus/pull/144), and running them on Lambda is in [#146](https://github.com/AnthusAI/Tactus/pull/146). The Lambda half runs locally against a fake table and has not run on real AWS yet. See [all hosts](/hosts/#status).
:::

::band
## The example in one file {#example}

This refund-reply procedure answers refund emails, escalates urgent senders, archives everything else, sends a digest of the archive every morning and raises an alarm if the mail feed goes quiet. The full file, with its specifications, is [`examples/86-reactive-refund-desk.tac`](https://github.com/AnthusAI/Tactus/blob/claude/project-thread-lrlxba/examples/86-reactive-refund-desk.tac).

```lua
Inbox {
    sources = {"email", "heartbeat"},
    dedupe_by = "id",
    when_nothing_matches = "archive",
    conflict = "all"
}

Outbox {
    channels = { email = {pace = "1m"} }
}

On.event "urgent_escalation" {
    source = "email",
    when = all_of(
        contains_any_ignoring_case("subject", {"chargeback", "lawyer", "urgent"}),
        never(ends_with_ignoring_case("from", "@example.com"))
    ),
    handle = function(event)
        Outbox.send {
            channel = "email",
            id = "escalation-" .. event.id,
            to = "duty-manager@example.com",
            body = "Urgent message from " .. event.from .. ": " .. event.subject
        }
        return Stop
    end
}

On.event "refund_request" {
    source = "email",
    when = any_of(
        contains_any_ignoring_case("subject", {"refund", "money back"}),
        starts_with_ignoring_case("subject", "re: refund")
    ),
    handle = function(event)
        Outbox.send {
            channel = "email",
            id = "refund-reply-" .. event.id,
            to = event.from,
            body = "Thanks for writing. We have started your refund and will confirm shortly."
        }
    end
}

On.timer "morning_digest" {
    every = "1d", at = "08:00", timezone = "America/Los_Angeles",
    handle = function(timer)
        local overnight_archived_events = Inbox.archived({since = timer.last_fired})
        Outbox.send {
            channel = "email",
            id = "digest-" .. timer.scheduled_for,
            to = "support-lead@example.com",
            body = "Unmatched messages since the last digest: " .. #overnight_archived_events
        }
    end
}

On.silence "mail_feed_went_quiet" {
    source = "heartbeat",
    after = "15m",
    handle = function(silence)
        Outbox.send {
            channel = "email",
            id = "silence-" .. silence.scheduled_for,
            to = "ops@example.com",
            body = "No heartbeat for " .. silence.quiet_for
        }
    end
}

Procedure { mode = "reactive" }
```

- **`Inbox`** says which sources the procedure listens to, how duplicates are recognised, and what happens to an event no rule wants.
- **`Outbox`** declares the channels replies may leave through, and how fast each sends.
- **`On.event`** rules are checked in the order written. `urgent_escalation` returns `Stop`, so an urgent refund request is escalated and does not also get the standard reply.
- **`On.timer`** fires on the procedure's clock. `timer.last_fired` lets the digest ask for exactly the events archived since the previous digest.
- **`On.silence`** fires when something expected does not happen: here, no heartbeat for 15 minutes.
- **`Procedure { mode = "reactive" }`** needs no body function. Its behaviour is its rules.

## How it runs {#lifecycle}

Start, receive, match and handle, archive, timers, outbox dispatch, stop.

1. An event arrives through a [front door](#front-doors). If its source is not in `Inbox.sources`, or its `dedupe_by` value was already seen, it is dropped. Otherwise it is recorded in the policy history as `event.receive` before any handler can act.
2. Rules are evaluated in declaration order. A handler that returns `Stop` ends handling of this event.
3. An event no rule matched is archived (or dropped, with `when_nothing_matches = "drop"`), and stays readable through `Inbox.archived`.
4. Timer and silence rules fire between events on the procedure's clock.
5. Queued messages leave at each channel's pace, and policy is asked again at dispatch time.

Handling is **serial**: one event at a time, in arrival order, so handlers need no locking. A handler may pause, for example on `Human.approve`, and resumes from its saved checkpoints. A handler that raises is logged and counted, and the next event runs. Nothing accumulates between events except what you write with `State`.

## Matching events {#rules}

Conditions are built from matchers, which are data and not code, so Tactus can print them, explain which leaf was true, and test them against a sample event without running a handler.

| Matcher | True when |
| --- | --- |
| `equals(field, value)` | the field is exactly `value` |
| `equals_ignoring_case(field, value)` | equal, ignoring case |
| `starts_with_ignoring_case(field, prefix)` | the field starts with `prefix` |
| `ends_with_ignoring_case(field, suffix)` | the field ends with `suffix` |
| `contains_any_ignoring_case(field, {words})` | at least one word is found |
| `contains_all_ignoring_case(field, {words})` | every word is found |
| `all_of(...)`, `any_of(...)`, `never(m)` | combine matchers |

For a condition the helpers cannot express, `when = function(event)` takes a plain pure function. It cannot call tools, agents or `Human`, and runs on a small budget. Prefer matchers. Writing `when = event.kind == "refund"` is refused at load time with an explanation, because Lua would evaluate the comparison before Tactus could see it.

## Timers, silence and the outbox {#timers}

`On.timer` takes `every` (`"30s"`, `"15m"`, `"6h"`, `"1d"`), and with a whole number of days an optional `at` (`"08:00"`) and `timezone` (an IANA name). A daily timer stays at 08:00 local time through daylight-saving changes. A missed slot fires once, late, never in a burst.

`On.silence` fires once when a source has produced no matching event for `after`, and stays quiet until one arrives again.

`Outbox.send` queues a message and returns at once. Each message needs a stable `id`, so a handler that runs twice does not send twice. The first message on a channel leaves immediately and each later one waits for the channel's `pace`. The runtime never sends mail itself: messages go to a callback, the terminal, a file, or a queue.

## Policy {#policy}

Three actions are recorded or decided by [policy](/policy/): `event.receive` (recorded, never refused), `timer.fire` (a denial skips the handler) and `outbox.send` (decided at dispatch time, not when a handler queues it). Both the author and the operator layer must allow. The example limits the outbox to three sends a day:

```
@id("three_outbound_messages_per_day")
forbid (principal, action == Tactus::Action::"outbox.send", resource)
when temporal {
    3 <= count for (t: Timepoint). where (
        formerly within 24h (Tactus::Action::"outbox.send"::response{ input.channel: _ } && tp(t))
    )
};
```

Four queued messages leave one minute apart. The first three pass, and the fourth is denied at dispatch time, archived with the denying rule id, and reported back to the procedure as an event from source `outbox` that a rule can react to. In reactive mode Tactus prunes policy history older than the longest `within` window in your policies, with identical verdicts, so a procedure that runs for months stays bounded.

::band{tone="muted"}
## Front doors: sending events in {#front-doors}

Three ways to deliver events to a running procedure. They share one inbox, so `dedupe_by` applies across all of them.

**From Python**

```python
import tactus

running = tactus.start("support.tac")
running.on_outbound(lambda message: print(message["to"], message["body"]))
running.send({"source": "email", "id": "m-1041", "subject": "Refund please", "from": "ada@example.org"})
running.stop()
```

**From the command line, to a named run**

```bash
tactus run support.tac --reactive --name support-inbox
tactus send support-inbox '{"source": "email", "id": "m-1041", "subject": "Refund please", "from": "ada@example.org"}'
```

A named run keeps its events, archive, outbox and `State` on disk, so it survives a restart. An event in flight when the process died is handled again, which is why `Outbox.send` ids matter.

**Piped JSON lines**

```bash
cat events.jsonl | tactus run support.tac --reactive --events -
```

## Inspect and test the rules {#testing}

```bash
tactus inbox show support.tac
tactus inbox test support.tac --event event.json
```

`inbox show` prints each rule's conditions as a tree. `inbox test` evaluates one sample event against every rule and reports which rules matched and which leaf conditions were true, without running any handler. In a `Specifications` block the same check is available as steps, and `tactus test --mock` runs them with no model:

```
Then the rule "refund_request" should match the sample event {"source": "email", "subject": "Refund please"}
Then the rule "urgent_escalation" should not match the sample event {"source": "email", "subject": "Refund please"}
```

Timers are tested by advancing the procedure clock, so a simulated day runs in microseconds.

::band
## On AWS Lambda {#lambda}

The same unchanged file runs as **one long-lived durable execution** that costs nothing while it waits. Nothing in the `.tac` file mentions AWS.

```
SQS + EventBridge --> forwarder Lambda --(1) put event--> DynamoDB inbox table
                                         \--(2) read the idle execution's callback id
                                          \--(3) SendDurableExecutionCallbackSuccess
                                                         |
                          reactive durable function <----+   (suspended, no compute billed)
                                  |
                                  +--> policy-checked Outbox messages --> SQS outbound queue
```

- The inbox lives in a DynamoDB table, the source of truth for what remains. A small forwarder function stores each event and wakes the sleeping execution through a durable callback.
- When the inbox is empty the execution suspends on a callback whose timeout is the next timer or silence deadline. An event arriving at the same moment is never stranded: each side writes first and reads second.
- Outbox messages that pass policy go to an SQS queue as JSON with the `channel` and `message_id` attributes.
- The Lambda entry point is `tactus.adapters.aws_durable.reactive_lambda_handler.handler`, configured by `TACTUS_PROCEDURE_PATH`, `TACTUS_REACTIVE_TABLE_NAME`, `TACTUS_REACTIVE_INBOX_ID` and `TACTUS_REACTIVE_OUTBOUND_QUEUE_URL`. Start exactly one execution per inbox.
- Handlers are at-least-once, and the policy history is saved with the execution, so a daily send limit counts sends made hours earlier in an earlier invocation.

**Ceilings.** AWS limits one durable execution to 30,000 operations, 100 MB and 1,000 pauses. Plan on roughly ten thousand events or five hundred pauses per execution. Rolling over into a successor execution before the ceiling is future work. Until then, an execution that reaches a ceiling fails and an operator starts a new one on the same inbox. Reactive procedures on AgentCore are not available yet.

Running as a durable function here is a choice of host for an always-on process. It is separate from durability for a single run that pauses, which is described on [Durable Lambda](/durable-lambda/). If you want an agent on AWS that answers events without a long-lived execution, see [reactive agents on AgentCore](/reactive-agents/#agentcore) and [on plain Lambda](/reactive-agents/#plain-lambda).

See [Choosing a host](/choosing-a-host/), [Durable Lambda](/durable-lambda/) and [all hosts](/hosts/).
