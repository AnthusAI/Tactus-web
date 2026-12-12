---
title: Sandboxing and the layer model
description: Tactus guards agents in layers. The Lua sandbox and Dogwood policy are in every run; Docker, the broker and a sealed network are optional layers you add for untrusted procedures. Includes the breaking changes in the 0.54 Lua sandbox.
type: page
---
::band{size="hero" eyebrow="Sandboxing"}
# Sandboxing and the layer model

No single technique makes agents safe, so Tactus layers them. Each layer reduces a different class of risk, and each one says plainly what it promises and what it does not.

::button{href="#layers" label="See the layers" size="lg"}

::band
## The layers {#layers}

| Layer | What it does | When it applies |
| --- | --- | --- |
| **1. Lua sandbox** | Limits procedure code to the primitives, modules and tools Tactus hands it. No direct route to Python, raw sockets or other processes. Files and environment variables are reachable only inside limits the operator sets. | Every run |
| **2. Dogwood policy in the runtime** | Rules that decide which actions agents and procedure code may take: tool calls, model calls, sub-procedures, human steps, files, web, host functions. An author layer in the `.tac` file and an operator layer in a separate file must both allow. See [Policy](/policy/). | Every run that has a policy |
| **3. Docker sandbox and broker** (optional) | Runs the procedure in an ephemeral container. Secrets stay outside; model calls and allowlisted host tools go through a host-side broker. Policy is then decided on the host, outside the container. | When you choose it |
| **4. Sealed network** (optional) | Removes the container's networking (`sandbox.network: none`) so the runtime cannot download code or send data out. | When you choose it, with the container |
| **Cloud, per invocation** | A fresh isolated execution per user or request, so users cannot leak into each other. See [Hosts](/hosts/): Lambda gives one function instance per run, and AgentCore gives one microVM per session, which is the default AWS host for agent procedures. [Choosing a host](/choosing-a-host/) says when to use each. | Multi-tenant deployments |

:::callout{kind="tip" title="Most procedures run without Docker"}
Layers 1 and 2 are in the Tactus runtime and need no container. Docker is a layer you add when the procedure is untrusted or you want secrets kept outside the runtime. `tactus run` can run directly on the host with `--no-sandbox` (or `sandbox.enabled: false`), the IDE uses Docker only when it is available, and embedding Tactus through `TactusRuntime` never starts a container. Policy is enforced in all of these. Without a container, `File` and `os.getenv` are confined by default (see [files and environment](#procedure-access)), but nothing contains code built to attack the runtime. See the [trust model](/trust-model/).
:::

On [AgentCore](/agentcore/), the hard network boundary is the runtime's network mode (`PUBLIC` or a VPC you control) together with the execution role's IAM permissions. Tactus policy is a check on actions that pass through Tactus; it is not an operating system firewall. AgentCore Policy at a Gateway is an extra operator layer, and both must allow. See [which controls each layer covers](/agentcore/#controls).

### What each layer promises

- The **Lua sandbox** and **policy** guard against mistakes, including mistakes in procedures written by a model. They run in the same process as the procedure, so they are not containment of code that is built to attack the runtime.
- The **Docker sandbox** is the containment boundary for untrusted procedures. With it, the policy is decided on the host, so nothing inside the container can change the rules or reset the history.
- The **sealed network** answers "what can it send out?"; the **broker** answers "what can it steal?", because credentials never enter the container.

::band{tone="muted"}
## Layer 1: the Lua sandbox {#lua}

Procedure code can use the Lua language, the injected primitives (`Log`, `State`, `Tool`, `Human`, `Procedure`, `File`, `Json`, `Host` and the rest), the agents, models and tools the procedure declares, and `require()` for `.tac` files under the procedure's directory, the Tactus standard library and modules the host application registers.

It cannot use `io`, the real `os`, `load`, `loadfile`, `dofile`, `string.dump`, `package.loadlib`, precompiled bytecode, or lupa's `python` bridge. Reading or replacing the metatables shared with the host is refused. A conformance suite checks each of these.

### Python objects are read through an allow-list

Every read or write that procedure code makes on a Python object passes through one check:

- Runtime objects such as `Log` or `Procedure` expose only the attribute names listed for their class. Reading anything else fails with a `Sandbox:` error.
- Nothing can be assigned: `Log.info = nil` fails.
- Returned values are plain data. Dicts, lists, dataclasses and Pydantic models arrive as Lua tables, **lists are 1-based**, dates become ISO 8601 strings and enums become their values.
- Other Python objects are opaque: procedure code can hold them and pass them back, but cannot read anything from them.

```lua
local outcome = Procedure.await_children({ children = { { id = "child-a" } } })
local first_child = outcome.children[1]   -- a Lua table, 1-based
Log.info("first child", { id = first_child.id })

Procedure.execution_context  -- error: Sandbox: 'execution_context' is not available
Log.info = nil               -- error: Sandbox: procedure code cannot modify 'info'
```

### Files and environment variables (0.56.0) {#procedure-access}

Without the Docker sandbox, procedure code reaches files and environment variables only inside limits the operator sets. Inside the sandbox nothing changes in practice, because the container already limited both.

- **`File` reads and writes only inside the procedure's folder.** A relative path means the folder that holds the `.tac` file, as it already did for `tactus.io`. Anything else is refused with an error that names the setting to change.
- **`os.getenv` returns `nil` unless the operator allowed the variable.** `TACTUS_MOCK_MODE` is always readable. Model provider keys are not affected, because agents and models get their keys from the runtime, not from procedure code. Reading a variable is also the policy action `env.read`.
- **The runtime's own files are refused.** Procedure code cannot read or write `.tactus` or `.tac` folders, the operator's policy file, saved state, traces or policy history. There is no setting to allow it.
- **The operator widens access, the procedure cannot.** Use `--allow-files <folder>` and `--allow-env <NAME>` for one run, `procedure_access.file_directories` and `procedure_access.environment_variables` in `~/.tactus/config.yml` for every run, `TACTUS_ALLOW_FILE_DIRECTORIES` and `TACTUS_ALLOW_ENVIRONMENT_VARIABLES` on a deployed host, or `allowed_file_directories` and `allowed_environment_variables` when embedding. A sidecar `.tac.yml` or project configuration that names them is ignored.

```bash
tactus run report.tac --no-sandbox --allow-files /data --allow-env SERVICE_REGION
```

Versions up to 0.55 allowed both by default. This is a breaking change; see the [upgrade notes](https://github.com/AnthusAI/Tactus/blob/main/docs/UPGRADING.md). These defaults stop mistakes and stop a procedure from helping itself to your files and keys. They run in the same process as the procedure, so they are not containment of hostile code: a `cli.` or `plugin.` tool runs with your full rights.

### Resource limits

Limits are off by default. Turn them on in the Tactus configuration:

```yaml
lua_sandbox:
  memory_limit_mb: 256
  time_budget_seconds: 30
```

Time is charged only while Lua instructions run, so waiting on a model, a tool or a person costs nothing. When the budget is spent, the procedure fails with `LuaSandboxTimeBudgetExceeded`, and wrapping the loop in `pcall` or a coroutine does not stop it. When embedding, pass `external_config={"lua_sandbox": {...}}` to `TactusRuntime`. In Docker runs the settings are forwarded into the container.

### Capabilities that act on the host by design

The Lua sandbox limits procedure code to its capabilities; it does not limit what those capabilities do. `Tool { use = "cli.<command>" }` runs a host command, `plugin.` tools import and call Python functions, standard library modules such as `tactus.io` and `tactus.web` touch files and the network, and host-registered modules can do anything the host gives them. Under a [policy](/policy/), `cli.` and `plugin.` tools run only when the operator's policy permits them.

::band
## Breaking changes in Tactus 0.54 {#breaking-changes}

Tactus 0.54 made the Lua sandbox match its documentation. Procedures that relied on the old behaviour need small changes.

:::callout{kind="warning" title="Check your procedures before upgrading"}
Run `tactus test your-procedure.tac --mock` on each procedure. A procedure that touches something that is now closed fails with a `Sandbox:` error that names it.
:::

| What changed | What to do |
| --- | --- |
| **Lists are 1-based.** Lists that procedure code reads from primitives, tools and host functions arrive as Lua tables, so `#items`, `ipairs(items)` and `items[1]` work. | Change `items[0]` to `items[1]`. Lists inside results from `Human.*`, `Procedure.*`, `Tool.get_all_calls`, `Host.call` and Python tools are affected. |
| **The `python` global is removed.** `python.eval`, `python.iter` and the rest of lupa's bridge are gone. | Use Lua: `ipairs(history)` replaces `python.iter(history)`. If you need Python behaviour, expose it as a host module or a `plugin.` tool. |
| **Host-module objects need an attribute allow-list.** Objects returned by host-registered modules are opaque unless their class declares which attributes procedure code may read. Dicts and lists are unaffected. | Add `lua_readable_attribute_names` to the class, or return plain data. |
| **Unlisted attributes fail.** Reading an attribute that is not on a runtime class's allow-list raises a `Sandbox:` error. | Use the documented Lua API of the primitive. |
| **Dicts are Lua tables.** `pairs()` works, and a missing key reads as `nil` instead of raising. Dataclass and Pydantic results become tables, so their methods are no longer callable. | Read fields instead of calling methods. |
| **Assigning to a Python object fails.** | Keep state in `State`. |
| **`require()` reads source only.** It refuses precompiled bytecode and modules whose real path leaves the procedure's directory and the standard library. | Keep modules under the procedure's directory. |

An embedding application that registers its own module:

```python
class ScoreHandle:
    lua_readable_attribute_names = frozenset({"name", "refresh"})

    def __init__(self, name):
        self.name = name

    def refresh(self):
        ...

runtime = TactusRuntime(procedure_id="example")
runtime.register_python_module("primus", primus_module)
```

Treat every host module as a capability grant: prefer narrow functions that take and return plain data over broad objects that expose files, the network, secrets or processes.

::band{tone="muted"}
## Layer 2: policy {#policy}

Policy is the layer that says what a procedure may do, rather than what it is able to reach. It is written in Dogwood, enforced by the runtime before every action, and works the same with or without a container. The [Policy page](/policy/) has working examples: hello world, rules over the run's history, an operator layer, and testing without a model.

```
@id("no_email")
forbid (principal, action == Tactus::Action::"send_email", resource);
```

::button{href="/policy/" label="Read: Policy"}

::band
## Layer 3: the Docker sandbox and broker (optional) {#docker}

Docker gives OS-level isolation: a fresh container per execution, your project directory mounted at `/workspace`, memory and CPU limits, and no access to the rest of your filesystem. It is not a hardened container by default: capabilities are not dropped and the root filesystem is writable.

```bash
tactus sandbox status      # check Docker and the sandbox image
tactus sandbox rebuild     # rebuild the image
tactus run agent.tac       # runs in the container; errors if Docker is unavailable
tactus run agent.tac --no-sandbox   # runs directly on the host, with a warning
```

- **The container is secretless.** Tactus refuses to pass common API-key environment variables into it.
- **A broker does the privileged work.** Model API calls and a small allowlist of host tools run in a host-side process, and results stream back into the container.
- **Decisions go through the broker too.** A [`Decision`](/decisions/#sandbox) asked inside the container is passed to the broker, which adds the provider key and sends the request only to the provider's own address.
- **Policy moves to the host.** The runtime inside the container asks the host before every action and reports every outcome. The host holds both policy layers, the operator's policy file and the history. If the container cannot reach the broker, the action is denied.

## Layer 4: a sealed network (optional) {#network}

The default container network is `bridge` and the broker is reached over TCP. Set `sandbox.network: none` to remove container networking entirely; `broker_transport: stdio` then carries the broker traffic. With nothing to steal and nowhere to send it, a compromised agent is much less useful. Seal the network for procedures you do not trust.

::band
## Where to go next {#next}

- [Trust model](/trust-model/), [Threat model summary](/threat-model/) and [When to use Tactus](/when-to-use-tactus/)
- [Policy](/policy/): rules that decide what agents may do
- [Guardrails for Agent Autonomy](/guardrails/): why layers, and what each one buys you
- Full reference: [`docs/SANDBOXING.md`](https://github.com/AnthusAI/Tactus/blob/main/docs/SANDBOXING.md) and [`docs/POLICY.md`](https://github.com/AnthusAI/Tactus/blob/main/docs/POLICY.md)

::button{href="/getting-started/" label="Get Started" size="lg"}
