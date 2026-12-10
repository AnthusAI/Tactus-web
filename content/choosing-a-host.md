---
title: Choosing a host and a durability model
description: Three questions with independent answers. Where does the procedure run (host), does one run need to pause and resume (durability), and does the agent react to events over time (reactive, built from short runs). A comparison table, a decision path and the combinations.
type: page
---
::band{size="hero" eyebrow="Hosts"}
# Choosing a host and a durability model

Three questions are easy to confuse, and they have independent answers.

1. **Where does the procedure run?** On your machine, on AWS Lambda, or on Amazon Bedrock AgentCore. This is the **host**.
2. **Does a single run need to pause and resume?** For a person's approval, for a date, for child procedures. This is **durability**.
3. **Does the agent react to events over time?** Emails, webhooks, clock ticks. This is a **reactive agent**, and it is built from **short runs**: one run per event.

The same `.tac` file runs on every host, and none of the three questions changes the procedure's code.

::button{href="#short" label="The short answer" size="lg"}

::band
## The short answer {#short}

| If you are building | Use | Read |
| --- | --- | --- |
| An agent that reacts to events over days or months | Short runs: one run per event, with a session | [Reactive agents](/reactive-agents/) |
| Any agent or LLM-heavy procedure on AWS | AgentCore | [AgentCore](/agentcore/) |
| A procedure that pauses for days for a person or a date, on AWS | A Lambda durable function | [Durable Lambda](/durable-lambda/) |
| A light event handler wired to SQS, S3 or DynamoDB triggers | Plain Lambda | [Reactive agents on plain Lambda](/reactive-agents/#plain-lambda) |
| A process you run and watch yourself, with rules you can inspect and dry-run | A reactive procedure (`Procedure { mode = "reactive" }`) | [Reactive procedures](/reactive-procedures/) |
| A script or a batch job | `tactus run`, anywhere | [Get started](/getting-started/) |

::band{tone="muted"}
## Hosts {#hosts}

| | Local | Plain Lambda | Lambda durable function | AgentCore Runtime |
| --- | --- | --- | --- | --- |
| Run length | Unlimited | 15 minutes | Pauses for days; see the quotas on [Durable Lambda](/durable-lambda/) | Up to 8 hours per session |
| Billed while waiting on a model | Your machine | Yes, you pay for the duration | Yes, while running | No CPU billing while the agent waits |
| A run that waits days for a person | You keep the process or rerun it | Not supported | Native: pauses and costs nothing | Tactus checkpoints plus a scheduler resume it |
| Memory between runs | File storage | DynamoDB table | The service's saved steps | AgentCore Memory |
| Native triggers | Cron, scripts | SQS, S3, DynamoDB, API Gateway and more | The same, through an alias | HTTP invocation, EventBridge Scheduler |
| Built in | Nothing | Nothing | Replay of finished steps | Memory, Gateway with policy, identity |
| Cold start | None | Very short | Very short | Seconds, because each session has its own sandbox (measured on the [AgentCore page](/agentcore/#verified)) |
| Availability | Anywhere | Most AWS regions | Fewer regions than plain Lambda | Fewer regions than Lambda; check yours before you choose |

**AgentCore is the default AWS host for agent procedures.** Agents spend most of their time waiting on a model or a tool, and AgentCore does not bill for CPU during that wait. A session can run for eight hours, and Memory, a Gateway with policy, and identity come with the service. That suits short-run reactive agents and most LLM-heavy procedures. Take the example of a support agent that answers a few dozen emails a day: each email is a short run, and most of each run is a model call, during which AgentCore does not bill CPU.

**Lambda durable functions are for workflows with long pauses.** When a step must stop partway through, keep its local context, and continue days later without paying while it waits, durable functions do that natively. AgentCore resumes a paused run from Tactus checkpoints and a scheduler instead, which works but is not native replay. Take a procedure that drafts an announcement, waits two days for a person to approve it, then waits out a cooling-off period: that is a durable function.

**Plain Lambda is for lightweight event handlers.** If an event arrives from SQS or S3 and a run takes seconds, a plain function with native triggers and very short cold starts is the simplest thing. Take a handler that classifies each object that lands in a bucket: there is nothing to pause, and the trigger is already there.

**Local is for building, testing and your own machines.** No cloud account is needed, and it runs a script, a batch job, or a short-run agent behind cron.

See [all hosts compared](/hosts/) for the differences in policy, storage and limits.

::band
## Durability {#durability}

Durability means a single run can stop and continue without redoing finished work. It has nothing to do with whether an agent reacts to events.

A procedure needs it when it calls `Human.approve` or another `Human.*` request, `Procedure.defer` (wait until a date), or `Procedure.await_children` (wait for external child runs). Finished steps are saved. When the run resumes, a saved model turn or tool call is returned from the save, so the model is not called again and a tool does not fire twice.

It works on every host: the command line and AgentCore resume from Tactus checkpoints, and Lambda durable functions resume natively. A procedure that never pauses does not need durability at all.

## Reactive agents {#reactive}

A reactive agent needs three things: memory of what happened, a clock for timers, and a rule that one event at a time is handled. A series of short runs supplies all three with a store, a scheduler and a lock, and no process stays alive. This is the recommended design for almost every reactive agent. See [Reactive agents from short runs](/reactive-agents/).

Two other designs exist, for narrower reasons.

- A **reactive procedure** (`Procedure { mode = "reactive" }` with `On.event`, `On.timer`, `On.silence` and `Outbox`) is one process that stays up and runs rules. Its rules are inspectable, dry-runnable and testable without a model, and it keeps Lua locals in memory. Choose it when you run and watch the process yourself, or want rule-level tooling. A reactive procedure can also run as a Lambda durable function that sleeps between events, described under [Reactive procedures on AWS Lambda](/reactive-procedures/#lambda).
- A **durable long-running run** is one run that is paused and resumed over a long time. Choose it when the thing that waits is one specific step in the middle of one specific task.

::band{tone="muted"}
## How they combine {#combine}

| Combination | Example |
| --- | --- |
| Short runs on a local machine | `tactus run --session` behind cron and a mail filter |
| Short runs on AgentCore | `tactus agentcore deploy --short-run-session`, ticks from EventBridge Scheduler |
| Short runs on plain Lambda | SQS FIFO into `tactus.session.lambda_handler.handler`, DynamoDB for memory |
| Short runs with a durable event | The agent's handler calls `Human.approve`; that one run pauses and resumes while other events queue behind it |
| A reactive procedure on a durable function | One long-lived function that sleeps between events |

## A decision path {#path}

1. Does anything react to events over time? If no, you want a plain procedure: run it with `tactus run` or invoke it on a host.
2. If yes, can a run be short? Almost always. Build it from short runs, give it a session, and move to step 4.
3. If you want a process that stays up and exposes inspectable rules, use a reactive procedure.
4. Pick the host. On AWS, start with AgentCore. Use plain Lambda when the work is a quick handler wired to native triggers.
5. Does one step need to pause for days? Add `Human.*`, `Procedure.defer` or `Procedure.await_children` in the procedure, and on AWS use a durable function or AgentCore's resume.

For instance, a refund desk that answers email and sometimes needs a manager's approval goes through the path like this. Events arrive over time, so it is a reactive agent (step 1). A run is a few seconds long, so it is built from short runs (step 2). It is an agent that mostly waits on a model, so it goes on AgentCore (step 4). A large refund needs a manager, so that one handler calls `Human.approve` and that one run pauses (step 5).

::button{href="/reactive-agents/" label="Reactive agents"}
::button{href="/agentcore/" label="AgentCore"}
::button{href="/durable-lambda/" label="Durable Lambda"}
::button{href="/hosts/" label="Hosts compared"}
