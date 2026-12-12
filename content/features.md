---
title: Features
description: 'Beyond prompts + hope: Tactus is a language + runtime for safe, reproducible tool-using agents—give them tools and a procedure, with approvals, durability, and the principle of least privilege.'
type: page
---
::band{size="hero"}
# Built for Real Systems

Tactus is a language + runtime for building tool-using agents that can run safely in production.

::band
## Built for real systems

The headline feature is not a keyword — it’s the control surface: sandboxing, capability control, durable HITL, and a secretless broker boundary (so even if something breaks in, there’s nothing valuable inside to steal).

:::card-grid{columns=3 label="Highlights"}
:::card{title="Optional Docker sandbox" icon="svg-box"}
Procedures always run in a Lua sandbox. For untrusted procedures, add a Docker container: keep the monkey in the box, and keep sensitive information out of the box.
:::

:::card{title="Policy in the runtime" icon="svg-lock"}
Dogwood rules decide which tool calls, model calls, human steps and file or web actions are allowed, with an author layer and an operator layer that must both agree. Enforced with or without Docker. [Read: Policy](/policy/)
:::

:::card{title="Decisions with calibrated answers" icon="svg-check-circle"}
A `Decision` block asks a decision model (Typesafe Jev or OpenAI Decisions) yes or no, choice and score questions about evidence, and returns numbers you can put a threshold on. Policy records the answers, so a rule can allow an action only after a check passed. [Read: Decisions](/decisions/)
:::

:::card{title="Sealed network option" icon="svg-wifi-off"}
When you use the Docker sandbox, you can set **network: none**. This reduces the blast radius: the agent can’t download arbitrary code or steal data directly from inside the runtime environment.
:::

:::card{title="API keys stay outside the sandbox" icon="svg-key"}
API keys never live in the runtime container, and never get passed into model prompts. The agent gets answers, not credentials.
:::

:::card{title="Brokered tools" icon="svg-cable"}
Tools that need secrets or privileged access can run outside the sandbox via a broker, streaming back results so the agent gets answers, not credentials. Host modules can expose broad application APIs through the same controlled boundary.
:::

:::card{title="Least privilege controls" icon="svg-lock"}
Give the right tools and context at the right time: default-deny capabilities, per-step tool access, host-module API boundaries, and approval gates.
:::

:::card{title="Durable + testable" icon="svg-save"}
Checkpoint long workflows, add HITL where needed, and measure reliability with specs + evaluations.
:::

:::card{title="Agent-level retry (with rollback)" icon="svg-check-circle"}
Retry a single agent turn on transient failures (and optional output validation failures) without committing partial turns into durable conversation state.
:::
:::

::band
{{icon check-circle}}

## Human-in-the-loop approvals

Approvals are a first-class primitive. When a workflow reaches an approval, it can suspend and wait—without hacks like “keep a process alive.”

::island{name="HitlReturnsAllDiagram"}

```lua
local approved = Human.approve({
    message = "Deploy to production?",
    timeout = 3600,
    default = false
})

if approved then
    deploy()
end
```

{{icon save}}

## Transparent durability

Long-running workflows are durable: they can pause, resume, and survive restarts. The key is transparency—the workflow’s durable “waiting” points are explicit in code and visible in behavior.

```lua
-- A durable workflow can pause...
local approved = Human.approve({
    message = "Publish these findings?",
    timeout = 3600,
    default = false
})

-- ...and resume later, without losing state.
```

{{icon box}}

## Optional Docker sandbox

Procedures always run in a Lua sandbox. For untrusted procedures, add a Docker container: keep the monkey in the box, and keep sensitive information out of the box.

```bash
tactus run agent.tac
tactus run agent.tac --no-sandbox
```

`tactus run` uses the Docker container by default. `--no-sandbox` runs on the host, where the Lua sandbox and policy still apply but nothing contains code built to attack the runtime. See the [trust model](/trust-model/).

{{icon wifi-off}}

## A sealed network, when you want one

The Docker sandbox uses the `bridge` network unless you set `sandbox.network: none`. With the network sealed, the procedure can’t download arbitrary code or send data out directly from inside the container. Model calls and allowlisted tool calls still happen through the host-side broker.

```yaml
sandbox:
  network: none
```

{{icon cable}}

## Brokered tools (secrets stay out of prompts)

Some tools need secrets or privileged access. Tactus supports a brokered model: sensitive tools run outside the sandbox, and the agent receives results—not credentials.

```lua
-- The broker can call privileged tools...
-- ...while keeping secrets outside the agent runtime.
-- The agent gets outputs, not API keys.
```

{{icon lock}}

## Capability control (least privilege)

Agents only get the tools you explicitly provide. The default posture is deny-by-default: no ambient access to files, shell, or network—only what you grant.

```lua
-- Tools are explicit; nothing is implicit.
agent = Agent {
    model = "openai/gpt-4o",
    tools = {
        create_contact,
        -- no other tools granted
    }
}
```

{{icon check-circle}}

## Specifications (executable behavior)

Specifications define what must be true. They help you test workflows, catch regressions, and build confidence before you run unattended in production.

```lua
Specifications([[
Feature: Safe deployments

  Scenario: Requires approval
    Given a deployment request
    When the workflow runs
    Then it should wait for approval
    And not deploy without confirmation
]])
```

{{icon check-circle}}

## Validation built in

Procedures declare typed inputs and outputs. The runtime validates inputs at the boundary, structures outputs, and makes failures explicit instead of silently drifting.

```lua
Procedure {
    input = {topic = field.string{required = true}},
    output = {approved = field.boolean{required = true}},
    function(input)
        -- ...
    end,
}
```

::band{columns="cta"}
## Ready to start building?

Follow a short walkthrough and build your first tool-using agent workflow.

::button{href="/getting-started/" label="Get Started" size="lg"}
