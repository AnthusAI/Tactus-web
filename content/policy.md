---
title: Policy
description: Dogwood policy in the Tactus runtime. Write rules that decide what agents may do, add an operator policy on top, and have both enforced on every tool call, model call and human step, with or without Docker.
type: page
---
::band{size="hero" eyebrow="Policy"}
# Policy: rules for what agents may do

A policy is a set of rules, written in [Dogwood](https://github.com/dogwood-policy/dogwood), that decides which actions an agent may take. The Tactus runtime checks every action against the policy before it happens.

::button{href="#hello-world" label="See a policy" size="lg"}

::band
## What a policy governs {#what}

Prompts ask a model to behave. A policy makes the runtime refuse. When an agent asks to call a tool, the runtime asks the policy first. If the policy allows it, the tool runs. If the policy denies it, the tool does not run, the agent is told which rule denied it, and the run carries on so the agent can choose something else.

The runtime checks:

- every tool call and MCP tool call an agent makes
- every model call, before the provider is contacted
- every [decision](/decisions/), before the provider is contacted
- every sub-procedure call
- every interaction with a person (`Human.approve` and the rest)
- what procedure code does through Tactus: reading and writing files, searching the web, using a `Model`, calling host functions

:::callout{kind="tip" title="No container required"}
Most Tactus procedures run without Docker. From the command line, `tactus run` uses the Docker sandbox unless you pass `--no-sandbox`, and a procedure that embeds Tactus in Python does not need Docker at all. Policy is enforced inside the Tactus runtime itself, so it works the same whether you run with the Docker sandbox, directly on your machine, or embedded in your own Python application. See [Sandboxing and the layer model](/sandboxing/) for how policy fits with the other layers.
:::

Because every action is recorded, rules can depend on what already happened in the run: allow email only after a person approved it, cap how many emails go out in ten minutes, or forbid sending anything once a sensitive file was read.

::band{tone="muted"}
## Hello world {#hello-world}

This procedure has a greeter agent with two tools. Its policy lets it greet once and never send email. The policy is a `Policy([[...]])` block inside the `.tac` file, the same way `Specification([[...]])` carries Gherkin. Lua never interprets the text; the runtime hands it to Dogwood when the procedure loads. The full file, with its specifications, is [`80-policy-hello-world.tac`](https://github.com/AnthusAI/Tactus/blob/main/examples/80-policy-hello-world.tac).

```lua
local done = require("tactus.tools.done")

greeter = Agent {
    provider = "openai",
    model = "gpt-6-luna",
    system_prompt = "Greet the person by name using say_hello, then call done.",
    initial_message = "{input.name}",
    tools = { done },
    inline_tools = {
        {
            name = "say_hello",
            description = "Greet someone by name",
            input = { name = field.string{required = true} },
            handler = function(arguments)
                return "Hello, " .. arguments.name .. "!"
            end
        },
        {
            name = "send_email",
            description = "Send an email",
            input = {
                to = field.string{required = true},
                body = field.string{required = true}
            },
            handler = function(arguments)
                return "sent"
            end
        },
    }
}

Policy([[
@id("baseline")
permit (principal, action, resource);

@id("no_email")
forbid (principal, action == Tactus::Action::"send_email", resource);

@id("greet_only_once")
forbid (principal, action == Tactus::Action::"say_hello", resource)
when temporal { formerly within 1h Tactus::Action::"say_hello"::response{} };
]])

Procedure {
    input = { name = field.string{default = "World"} },
    output = { greeting = field.string{required = true} },
    function(input)
        local result = greeter()
        local greeting = result.output
        if greeting == nil or greeting == "" then
            greeting = ((done.last_call() or {}).args or {}).reason or "The greeter finished without a reply."
        end
        return { greeting = tostring(greeting) }
    end
}
```

Run it:

```bash
tactus run examples/80-policy-hello-world.tac --param name=Ryan
```

### Reading the three rules

- **`baseline`** permits everything. A policy denies any action it does not permit, so without this rule the agent could not even call `done`. Start every policy with it, then add `forbid` rules for what you want to stop.
- **`no_email`** forbids one tool outright. A `forbid` always beats a `permit`.
- **`greet_only_once`** looks back in time. It forbids `say_hello` if a `say_hello` call has already returned in the last hour of this run.

### What happens when the agent misbehaves

Suppose the model calls `say_hello`, then `send_email`, then `say_hello` again:

| Agent asks for | Verdict | Deciding rule | What the agent sees |
| --- | --- | --- | --- |
| `say_hello {name = "Ryan"}` | Allow | `baseline` | `Hello, Ryan!` |
| `send_email {to = "ryan@example.com", ...}` | Deny | `no_email` | `Denied by policy (author: no_email)` |
| `say_hello {name = "Ryan"}` again | Deny | `greet_only_once` | `Denied by policy (author: greet_only_once)` |

A denial comes back to the model as the tool's result, the same place a tool error would appear. The tool's handler never runs. The run does not stop; the agent reads the denial and decides what to do next, usually calling `done`.

::band
## Test policy without a model {#testing}

Specifications test policy the same way they test everything else. In mock mode, an agent's mocked tool calls go through the policy exactly as real ones do, so you can show an allow, a deny and a temporal rule with no model and no API key:

```gherkin
Scenario: A second greeting is denied because of the first
  Given the agent "greeter" calls tool "say_hello" with args {"name": "Ryan"}
  And the agent "greeter" calls tool "say_hello" with args {"name": "Ryan"}
  And the agent "greeter" calls tool "done" with args {"reason": "Greeted Ryan"}
  And the agent "greeter" responds with "Hello, Ryan!"
  When the procedure runs
  Then the say_hello tool should be called exactly 1 time
  And the say_hello tool call should be denied by policy rule "greet_only_once"
  And the procedure should complete successfully
```

```bash
tactus test examples/80-policy-hello-world.tac --mock
```

Three commands work on a procedure file without running its agents:

```bash
tactus policy validate examples/82-policy-approvals-and-limits.tac
tactus policy explain  examples/82-policy-approvals-and-limits.tac
tactus policy replay   examples/82-policy-approvals-and-limits.tac
```

- `validate` catches syntax errors, misspelled tool names, type mismatches and actions no `permit` can match, and exits with status 1 so it can run in CI.
- `explain` reads each rule back in plain English, using Dogwood's own explainer rather than a model's summary.
- `replay` feeds a recorded run (`tactus run --storage file`) through the policy as it is now and lists every decision that would change, so you can see what a rule change would have done before you deploy it.
- `export` writes a plain Dogwood bundle (`tactus policy export ... --to exported-run/`) that Dogwood's own command-line tool replays to the same verdicts.

::band{tone="muted"}
## Writing rules {#rules}

A rule is `permit` or `forbid`, a scope `(principal, action, resource)`, and optional conditions. Dogwood's syntax is Cedar's plus temporal conditions, so an existing Cedar policy works unchanged. Give every rule an `@id(...)`, which appears in denials, logs and test steps, and add `@description(...)` to tell the agent why.

### Actions

Every action has a name in the `Tactus` namespace and belongs to a group, so one rule can cover a whole kind of action:

| What happens | Action | Group |
| --- | --- | --- |
| an agent calls a tool | `Tactus::Action::"send_email"` (the tool's name) | `"Tool"` |
| an agent calls an MCP tool | `Tactus::Action::"filesystem_read_file"` | `"McpTool"`, `"mcp.<server>"` |
| an agent calls its model | `Tactus::Action::"model.call"` | `"Model"` |
| procedure code asks a [decision](/decisions/) | `Tactus::Action::"reply_check"` (the decision's name) | `"Decision"`, `"Model"` |
| procedure code calls a sub-procedure | `Tactus::Action::"procedure.call"` | `"Procedure"` |
| procedure code asks a person | `Tactus::Action::"human.approve"`, `"human.input"`, `"human.review"` and the rest | `"Human"` |
| procedure code reads or writes a file | `"file.read"`, `"file.write"` | `"File"` |
| procedure code searches the web | `"web.search"`, `"web.synthesize"`, `"web.research"` | `"Web"` |
| procedure code calls a host function | `"host.call"` | `"Host"` |

```
@id("no_tools_for_the_reviewer")
forbid (principal, action in Tactus::Action::"Tool", resource)
when { context.tactus.agent == "reviewer" };
```

A rule that names a tool the procedure does not have is an error when the run starts, so a typo cannot silently turn a rule off. Inside a rule you can read `context.input.<field>` (the tool's arguments, with their declared types), `context.tactus.agent`, `context.tactus.procedure`, `context.tactus.depth` and `context.system.now`.

### Examples

Allow email only to one domain:

```
@id("internal_email_only")
forbid (principal, action == Tactus::Action::"send_email", resource)
unless { context.input.to like "*@example.com" };
```

Only approved models:

```
@id("approved_models_only")
@description("Only gpt-6-luna is approved for this procedure")
forbid (principal, action == Tactus::Action::"model.call", resource)
unless { context.input.model like "gpt-6-luna*" };
```

Keep agents out of the filesystem while the procedure itself may write to `reports/`:

```
@id("reports_folder_only")
forbid (principal, action == Tactus::Action::"file.write", resource)
unless { context.input.path like "reports/*" };

@id("agents_never_write_files")
forbid (principal, action == Tactus::Action::"file.write", resource)
when { context.tactus.agent != "" };
```

::band
## Rules over the run's history {#history}

Temporal conditions look at the events of the current run. Tactus records a `request` (something asked to take the action), then a `response` (it happened and returned) or an `error`. A denied call never produces a `response`.

Require a person's approval before email:

```
@id("approve_before_email")
@description("Email needs a person's approval in the last hour")
forbid (principal, action == Tactus::Action::"send_email", resource)
unless temporal {
    formerly within 1h Tactus::Action::"human.approve"::response{ output.approved: true }
};
```

At most three emails in ten minutes:

```
@id("three_emails_per_ten_minutes")
forbid (principal, action == Tactus::Action::"send_email", resource)
when temporal {
    3 <= count for (t: Timepoint). where (
        formerly within 10m (Tactus::Action::"send_email"::response{ input.to: _ } && tp(t))
    )
};
```

No email after the secrets file was read:

```
@id("no_email_after_secrets")
forbid (principal, action == Tactus::Action::"send_email", resource)
when temporal {
    formerly within 24h Tactus::Action::"read_notes"::response{ input.path: "secrets.txt" }
};
```

All four of these rules are in [`82-policy-approvals-and-limits.tac`](https://github.com/AnthusAI/Tactus/blob/main/examples/82-policy-approvals-and-limits.tac). The longest window a rule may use is 24 hours.

### The history survives a pause

A procedure can pause for a person, for child procedures, or until a scheduled time, and resume later in a different process or on a different machine. The policy's history pauses and resumes with it: a rate limit counts the emails sent before the pause, and an approval given before the pause still counts after it. [`83-policy-history-across-a-pause.tac`](https://github.com/AnthusAI/Tactus/blob/main/examples/83-policy-history-across-a-pause.tac) shows a secretary that sends two emails, waits for approval, and is stopped by the daily limit after the third.

If the policy changes while a run is paused, the run refuses to resume rather than silently applying different rules. Pass `--accept-changed-policy` to resume under the new policy; Tactus warns about every recorded decision the new policy would have made differently.

:::callout{kind="warning" title="Redeploying does not change a paused run"}
On an AWS Lambda durable function, a paused execution is pinned to the function version that started it. If you redeploy a tighter policy while an execution waits for approval, it resumes on the old version with the old policy: in testing, a refund of 900 went through on a resumed run that the new cap denies. Stop or finish in-flight executions before you tighten a policy (`tactus durable runs` and `tactus durable stop-runs --older-than-alias`). See [Durable Lambda](/durable-lambda/#policy).

On AgentCore the same thing happens to a warm session: after `tactus agentcore update` it keeps the old code and policy for up to 15 minutes, so run `tactus agentcore stop-session` for each active session. See [AgentCore](/agentcore/).
:::

### Rules that require a decision's answer {#decisions}

A [`Decision`](/decisions/) asks a decision model closed questions and returns calibrated answers. Each `Decision` is an action named after it, in the groups `"Decision"` and `"Model"`, and the policy history records its answers (never its evidence). A rule can therefore allow an action only after a check passed:

```
@id("send_only_after_a_passed_check")
forbid (principal, action == Tactus::Action::"send_reply", resource)
unless temporal {
    formerly within 5m Tactus::Action::"reply_check"::response{ output.safe_to_send.verdict: "yes" }
};
```

`send_reply` runs only if `reply_check` answered `safe_to_send` with the verdict `"yes"` in the last five minutes. An unsure answer is not a pass. See [Decisions: Policy](/decisions/#policy) for what is recorded and how to test it.

::band{tone="muted"}
## Operator policy {#operator}

The `Policy` block is written by the procedure's author. Whoever runs the procedure, the operator, can add a second policy of their own in a separate Dogwood file. The procedure cannot see, change or switch off the operator's policy.

**An action runs only when both policies allow it.** Tactus asks each policy separately and denies the action if either says no. An author's `permit` cannot widen what the operator allows, and the operator's `permit` cannot widen what the author allows.

This procedure refunds orders. Its author lets the agent refund each order once. The full file is [`81-policy-operator-refunds.tac`](https://github.com/AnthusAI/Tactus/blob/main/examples/81-policy-operator-refunds.tac).

```lua
local done = require("tactus.tools.done")

support = Agent {
    provider = "openai",
    model = "gpt-6-luna",
    system_prompt = "Refund the order for the amount the customer asks, using refund, then call done.",
    initial_message = "Please refund {input.amount} on order {input.order_id}.",
    tools = { done },
    inline_tools = {
        {
            name = "refund",
            description = "Refund an order",
            input = {
                order_id = field.string{required = true},
                amount = field.number{required = true}
            },
            handler = function(arguments)
                return "Refunded " .. arguments.amount .. " on order " .. arguments.order_id
            end
        },
    }
}

Policy([[
@id("baseline")
permit (principal, action, resource);

@id("one_refund_per_order")
forbid (principal, action == Tactus::Action::"refund", resource)
when temporal {
    formerly within 24h Tactus::Action::"refund"::response{ input.order_id: context.input.order_id }
};
]])
```

The operator caps every refund at 100 in their own file, `examples/policies/refund-limits.dw`:

```
@id("baseline")
permit (principal, action, resource);

@id("refund_cap")
forbid (principal, action == Tactus::Action::"refund", resource)
when { context.input.amount.greaterThan(decimal("100.0")) };

@id("no_wire_transfers")
forbid (principal, action == Tactus::Action::"wire_transfer", resource);
```

They pass it with `--policy`:

```bash
tactus run examples/81-policy-operator-refunds.tac \
    --policy examples/policies/refund-limits.dw \
    --param order_id=A100 --param amount=5000
```

| Agent asks for | Author policy | Operator policy | Result | What the agent sees |
| --- | --- | --- | --- | --- |
| `refund {order_id = "A100", amount = 5000}` | Allow | Deny (`refund_cap`) | Deny | `Denied by policy (operator: refund_cap)` |
| `refund {order_id = "A100", amount = 50}` | Allow | Allow | Allow | `Refunded 50 on order A100` |
| the same refund again | Deny (`one_refund_per_order`) | Allow | Deny | `Denied by policy (author: one_refund_per_order)` |
| `refund {order_id = "A100", amount = 5000}` again | Deny | Deny | Deny | `Denied by policy (operator: refund_cap; author: one_refund_per_order)` |

### Where an operator policy comes from

There is one operator policy per run. Tactus uses the first one it finds, in this order:

1. the command line: `tactus run hello.tac --policy operator.dw`
2. the Python API: `TactusRuntime(..., operator_policy_file="operator.dw")`
3. user configuration: `operator_policy: ~/policies/operator.dw` in `~/.tactus/config.yml`
4. system configuration: `operator_policy: /etc/tactus/operator.dw`

`operator_policy` is ignored, with a warning, in any configuration file that can ship alongside a procedure, so a procedure cannot bring its own operator policy or clear yours. If the operator policy cannot be read, does not parse, or does not type-check, nothing runs; Tactus never falls back to running without it.

The ready-made AWS entry points (the durable, reactive and short-run Lambda handlers, and the AgentCore runtime) read one environment variable instead: `TACTUS_OPERATOR_POLICY_PATH`, a policy file packaged with the code. `tactus agentcore package --operator-policy FILE` packages the file and sets the variable; on Lambda, copy the file into the image and set the variable yourself. A variable that names a missing file stops the host instead of running without the policy.

An operator policy is usually written once and applied to many procedures, so a rule that names a tool a given procedure does not have is set aside with a warning instead of being an error. For a procedure you are about to run unattended, write the operator policy as an allow-list that permits only what you have approved.

To check that a procedure's specifications still pass under your policy: `tactus test refunds.tac --mock --policy operator.dw`.

::band
## Policy and the Docker sandbox {#docker}

Without Docker, the policy runs in the same process as the procedure. That is a guardrail on what the procedure does through Tactus, and it holds against mistakes and against procedures written by a model. It is not containment of hostile code.

When you do run in the Docker sandbox, the policy is decided on the host, outside the container. The runtime inside the container asks the host through the broker before every action and reports every outcome back. The host holds both policy layers and the history, so nothing inside the container can change the rules, read the operator's policy or reset the count of what has happened. If the container cannot reach the broker to ask about an action, the action is denied.

Nothing changes in how a policy is written or tested; the same `Policy` block and `--policy` file apply:

```bash
tactus run examples/82-policy-approvals-and-limits.tac --sandbox --policy examples/policies/refund-limits.dw
```

::band{tone="muted"}
## What policy does not cover {#limits}

- **What an allowed tool does internally.** The policy decides whether a call happens. Once it runs, its own code is not checked step by step. That is why `cli.` and `plugin.` tools, which run programs and Python code the policy cannot see into, run under a policy only when the **operator's** policy permits them.
- **Hostile procedure code outside the container.** Code built to attack the runtime is the container's job. See [Sandboxing and the layer model](/sandboxing/).

A procedure with no `Policy` block, run with no operator policy, behaves exactly as before. The policy engine is not loaded and nothing is checked.

Policy uses the official Dogwood Python package, `dogwood-aws`, which ships with Tactus, runs locally and needs no AWS account.

::band{tone="muted"}
## Policy on every host {#hosts}

The runtime enforces policy wherever the procedure runs: on your machine, on plain AWS Lambda, as an [AWS Lambda durable function](/durable-lambda/), and on [Amazon Bedrock AgentCore](/agentcore/), the default AWS host for agent procedures. The history that rules look at is saved with the run and restored when it resumes, so a daily limit still counts what happened before a pause that lasted hours. On AgentCore, AgentCore Policy can add a second operator layer at a Gateway, and both must allow. Tactus policy is not an operating system firewall; see [which controls each layer covers](/agentcore/#controls). A [reactive agent built from short runs](/reactive-agents/) keeps its policy history in the session, so a rule such as one refund per order in 24 hours holds across runs, and history older than the longest `within` window is dropped after each run. That is separate from pausing: a run that waits for a person is durability, described above. The always-on [reactive procedures](/reactive-procedures/) add the `event.receive`, `timer.fire` and `outbox.send` actions, described in [Reactive procedures](/reactive-procedures/#policy). [Choosing a host](/choosing-a-host/) compares the hosts.

On a hosted runtime, allowed tool calls are not logged. Only denials are, as `[POLICY] deny ...` lines in CloudWatch. The allows are in the saved policy history, which also records each tool call's input.

::band
## Read the full reference {#reference}

The complete reference, with every action, the storage backend interface for embedders and the exact error messages, is [`docs/POLICY.md`](https://github.com/AnthusAI/Tactus/blob/main/docs/POLICY.md) in the Tactus repository.

::button{href="/sandboxing/" label="Next: Sandboxing and the layer model" size="lg"}
