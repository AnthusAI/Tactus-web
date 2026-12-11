---
title: Tactus threat model summary
description: What Tactus protects, who might attack or fail, what stops each case today, and which risks are still open. A high-level summary of the threat model and risk register published in the Tactus repository.
type: page
---
::band{size="hero" eyebrow="Threat model"}
# Threat model summary

How we think Tactus can be attacked or can fail, what stops each case today, and what is still open. Use it to judge whether Tactus is safe enough for your use.

::button{href="#open" label="What is still open" size="lg"}

::band
## About this page {#about}

This is a summary. The full threat model and risk register, with every threat, the review log and the planned work, is [THREAT_MODEL.md](https://github.com/AnthusAI/Tactus/blob/main/docs/THREAT_MODEL.md) in the Tactus repository, and it is the document to trust if the two ever differ. This page describes Tactus 0.56.0. Read the [trust model](/trust-model/) first: it defines the parties used below.

Status words follow the repository document. **Controlled** means a default control stops it. **Partly** means a control exists but has a stated gap or must be switched on. **Open** means nothing in Tactus stops it today.

::band{tone="muted"}
## What we are protecting {#assets}

| Asset | Examples | Why it matters |
| --- | --- | --- |
| **The operator's machine and account** | Files, shell, SSH keys, cloud credentials | A procedure runs with the operator's rights unless a container is used |
| **Secrets** | Model provider keys, tool credentials, tokens in environment variables | Theft costs money and opens other systems |
| **The systems tools can change** | Payments, email, tickets, databases, production deploys | The whole point of an agent is that it acts. A wrong action is the main harm |
| **Data in the run** | Inputs, documents, tool results, conversation history, checkpoints | It may be personal or confidential, and it is stored and sent to a model provider |
| **The integrity of decisions** | Policy verdicts, approvals, the recorded history that rules read | If these can be forged or skipped, every other control is weakened |
| **Other tenants** | Another user's history, state or files | Leaks between users are the classic failure of shared agent systems |
| **Money and availability** | Token spend, compute, a run that never ends | Runaway loops are common and expensive |

## Who might attack, or fail {#actors}

| Actor | Capability | Typical goal |
| --- | --- | --- |
| **A mistaken agent** | Calls any tool it was given, with any arguments | None. It is wrong, confidently |
| **A manipulated agent** | The same, steered by text it read (prompt injection) | Exfiltrate data, take an unwanted action |
| **A mistaken author** (person or model) | Writes procedure code with a bug | None. Deletes the wrong file, loops forever |
| **A hostile author** | Writes procedure code or a sidecar file meant to attack whoever runs it | Steal secrets, run code on the operator's machine |
| **A hostile tool or MCP server** | Runs its own code when called; returns text the agent will read | Steal what it is sent, inject instructions |
| **Someone on the same machine or network** | Can reach local sockets and ports, read shared folders | Use the operator's keys, read run data, answer approvals |
| **Another tenant** | A legitimate user of the same deployment | Read someone else's run |
| **A compromised dependency** | Code in a package Tactus installs | Anything the runtime can do |

::band
## Threats by area {#threats}

:::card-grid{columns=3 label="Threat areas"}
:::card{title="A. The agent misbehaves"}
Wrong tool, harmful arguments, harmful order, prompt injection, data leaks through outbound tools, runaway loops, an approver who misunderstands the request.

**Controls:** per-agent and per-turn tool sets, policy rules over arguments and over the run's history, human approval, iteration limits.

**Status:** Controlled or Partly. A rule only protects you when someone writes it. Nothing detects prompt injection, so assume it succeeds and limit what it can reach.
:::

:::card{title="B. Procedure code misbehaves"}
Mistaken code touching files or secrets, hostile code escaping the Lua sandbox, code rewriting its own policy, resource exhaustion, `cli.` and `plugin.` tools, a sidecar `.tac.yml` that weakens the sandbox.

**Controls:** since 0.56.0, `File` and `os.getenv` are confined by default and widened only by the operator. The Lua sandbox removes the Python bridge and the real `os` and `io`.

**Status:** Controlled against mistakes. Partly against hostile code, by design: use the container.
:::

:::card{title="C. Tools and servers misbehave"}
A tool that does more than its name says, an MCP server that returns instructions to the agent, a secret in a tool result that reaches the provider, a compromised dependency.

**Controls:** policy decides whether a call happens. Nothing inspects what an allowed tool does inside, and nothing filters tool results.

**Status:** Open by nature or Partly. Review tools as you review code.
:::

:::card{title="D. The container and its broker"}
Provider keys reaching the container, data sent out from it, damage to the mounted workspace, container escape, local services reached by the wrong client.

**Controls:** keys are not passed in and policy is decided on the host. `sandbox.network: none` removes networking.

**Status:** Partly. The default network is `bridge`, the key filter is a block-list, and the workspace is writable by design. Use version control.
:::

:::card{title="E. Data at rest and in transit"}
Checkpoints and history read by someone else, logs with prompts or personal data, run data sent to an unintended provider, one tenant reading another's run, a resumed run acting on stale state.

**Controls:** storage on disk uses the operator's file permissions; policy decides every model call; per-invocation hosts start clean.

**Status:** Partly or Open. No encryption or redaction yet, and tenant scoping is the embedding application's job.
:::

:::card{title="F. People and process"}
The wrong person answering an approval, documentation that promises more than the runtime enforces, no private way to report a vulnerability.

**Controls:** the channel decides who can answer; the trust model and this page state limits plainly.

**Status:** Partly. Tactus records no identity for an answer.
:::
:::

::band{tone="muted"}
## What changed in 0.56.0 {#changed}

Two risks that mattered most to people running without Docker were closed by default in Tactus 0.56.0.

- **Files.** `File` is confined to the procedure's folder and resolves relative paths against it, as `tactus.io` already did. The runtime's own files (`.tactus` and `.tac` folders, the operator's policy file, saved state and policy history) are refused.
- **Environment variables.** `os.getenv` returns only variables the operator allowed, and reading one is the policy action `env.read`.

The operator widens either with `--allow-files` and `--allow-env`, or the matching configuration. Configuration that ships with a procedure cannot. This is a breaking change from 0.55; see the [upgrade notes](https://github.com/AnthusAI/Tactus/blob/main/docs/UPGRADING.md). Remaining exposure is code built to attack the runtime, and permitted `cli.` and `plugin.` tools.

::band
## What is still open {#open}

The repository document keeps a risk register with likelihood, impact, a plan and an issue for each entry. In plain terms, the open items are:

- **Secrets in the container.** The filter that keeps provider keys out is a block-list of known names. The plan is an allow-list.
- **The container is not hardened by default.** The network is `bridge`, the root filesystem is writable and capabilities are not dropped.
- **Sidecar `.tac.yml` files** from an untrusted source can change mounts, limits or sandbox settings. Treat them as code.
- **`cli.` and `plugin.` tools** run freely in a procedure that has no policy at all.
- **Local services** (broker, IDE backend, control channel) are under security review.
- **Tenant separation** depends on the embedding application scoping storage.
- **Resuming a run** does not yet check that inputs and source are unchanged.
- **No per-run spending cap**, and no redaction of secrets in tool results and logs.
- **Prompt injection** has no fix. The answer is to keep narrowing what an agent can reach.
- **Documentation honesty** is itself a risk, which is why these pages state limits and the version they describe.

:::callout{kind="note" title="Reporting a problem"}
Please do not open a public issue for a vulnerability. The Tactus repository document says how to report one privately.
:::

## What this means in practice {#practice}

- If the procedure is yours, or reviewed, run it any way you like and add policy for the actions that matter.
- If it is not reviewed, or comes from someone else, run it in the Docker sandbox with an operator policy and, for strangers, `sandbox.network: none`.
- If you serve many users, use a per-invocation host and scope storage yourself.

The [trust model](/trust-model/) has the full table, and [When to use Tactus](/when-to-use-tactus/) says when a different tool is the better answer.

::button{href="/trust-model/" label="Read the trust model" size="lg"}
