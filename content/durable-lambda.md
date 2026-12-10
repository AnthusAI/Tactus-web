---
title: Durable Lambda - run a procedure as an AWS Lambda durable function
description: A procedure that waits for a person, a date, or other runs can run as an AWS Lambda durable function with no change to the .tac file. Finished steps are saved, waiting costs no compute. Deploy, invoke, approve and tear down, with limits and preview status.
type: page
---
::band{size="hero" eyebrow="Host: AWS Lambda"}
# Run a procedure as a Lambda durable function

A procedure that waits for a person, waits for a date, or simply runs for a long time can run as an [AWS Lambda durable function](https://docs.aws.amazon.com/lambda/latest/dg/durable-functions.html). You do not change the procedure. Finished steps are saved, so when the function pauses and later resumes, they are not run again. While it waits, no compute is billed.

Durability is about **one run pausing and resuming**. It is not what makes an agent reactive. An agent that answers events over time is usually built from [short runs](/reactive-agents/) instead, with no function that stays alive. Choose a durable function when a step must stop partway through, keep its local context, and continue days later. On AWS, [AgentCore](/agentcore/) is the default host for agent procedures, and plain Lambda suits light event handlers; [Choosing a host](/choosing-a-host/) says when each fits.

::button{href="#deploy" label="Deploy it" size="lg"}

:::callout{kind="warning" title="Preview"}
The adapter is in open pull request [#145](https://github.com/AnthusAI/Tactus/pull/145). The example stack was run on real AWS in us-east-2 on 9 December 2026: deploy, invoke through the `live` alias, approval through the endpoint, the timed wait and the callback timeout all worked, and the drafting step with a real model ran once and was not repeated on replay. Executions that last for days have not been run. See [all hosts](/hosts/#status).
:::

::band
## The procedure has no AWS in it {#same}

The example [`85-durable-long-running.tac`](https://github.com/AnthusAI/Tactus/blob/main/examples/85-durable-long-running.tac) drafts an announcement, asks a person to approve it, then waits out a cooling-off period:

```lua
Procedure {
    input = {
        topic = field.string{required = true},
        cooling_off_until = field.string{default = "2030-01-01T00:00:00Z"}
    },
    output = {
        approved = field.boolean{required = true},
        announcement = field.string{required = true}
    },
    function(input)
        local draft_turn = drafter({message = "Draft a two sentence announcement about: " .. input.topic})
        local draft = tostring(draft_turn.output)

        local approved = Human.approve({
            message = "Publish this announcement? " .. draft,
            timeout = 86400,
            default = false
        })

        if not approved then
            return { approved = false, announcement = "" }
        end

        Procedure.defer({
            key = "cooling-off",
            resume_at = input.cooling_off_until,
            reason = "wait out the cooling-off period before publishing"
        })

        return { approved = true, announcement = draft }
    end
}
```

Three steps matter: an agent turn, a person's approval with a one-day timeout, and a timed wait. After the person approves, the drafting turn is **not** run again. The draft they approved is the draft that is published.

```bash
tactus test examples/85-durable-long-running.tac --mock
```

`tactus run` uses the Docker sandbox by default. To run the file without Docker, add `--no-sandbox`:

```bash
tactus run examples/85-durable-long-running.tac --no-sandbox
```

## How each construct maps to Lambda {#mapping}

| In the procedure | On Lambda |
| --- | --- |
| An agent turn, a model call, a tool call | A saved step. On resume the saved result is returned, so the model is not called again and tools do not fire again. |
| `Human.approve`, `input`, `review`, `select`, `multiple`, `escalate` | A durable callback. The function sends the `callback_id` to your approval channel and suspends. The `timeout` option becomes the callback timeout, and `default` is used if nobody answers. |
| `Procedure.defer({ key, resume_at, reason })` | A durable wait until `resume_at`. If it has already passed the function continues at once. |
| `Procedure.await_children({ children, mode })` | A durable wait on child executions, until all (`"all"`) or any one (`"any"`) finish. |
| `Procedure.run` of a sub-procedure | A child context, replayed with its parent. |
| Dogwood policy history | Saved with the run and restored on resume. |

:::callout{kind="tip" title="Write replay-safe code"}
When a durable function resumes, your procedure starts from the top and every finished operation returns its saved result. Code between operations runs again, so put anything non-deterministic (time, random numbers, outside calls) inside a checkpointed step. Give `Procedure.defer` a stable `key` and derive `resume_at` from input or a saved step. If either changes on replay the run fails closed rather than quietly waiting for a different time.
:::

## Policy across pauses {#policy}

The policy history is saved with the run and restored on resume. A daily limit on emails still counts the emails sent before an approval that took hours, and earlier events keep the times they were recorded. If the author or operator policy changed while the run was paused, the resume fails closed unless the operator resumes it on purpose with `accept_changed_policy`. See [Policy](/policy/).

:::callout{kind="warning" title="A paused run keeps the policy it started under"}
A paused durable execution is pinned to the function version that started it. If you redeploy a tighter policy while an execution waits for approval, it resumes on the **old** version with the **old** policy. In testing, a refund of 900 went through on a resumed run that the new cap denies. Before you tighten a policy, stop or finish the in-flight executions with `aws lambda stop-durable-execution --durable-execution-arn <arn>`, then deploy. A redeploy while an execution is paused also blocks CloudFormation from cleaning up the old function version until that execution ends: one deploy took 508 seconds for this reason.
:::

### Seeing what the policy decided {#audit}

Allowed calls are not logged on a durable function. Every denial is a `[POLICY] deny <action> requested by ...` line, with the deciding rules, in the function's CloudWatch log group, so that log shows denials only. The allows live in the saved policy history, which is part of the execution's saved steps and is visible in the execution history (`aws lambda get-durable-execution-history`). The final `Result` of the execution is in `aws lambda get-durable-execution`.

In procedure code, a denied tool call never ran, so `last_call().result` is nil. Check it before reading fields from it.

::band{tone="muted"}
## Deploy, run, approve, tear down {#deploy}

The commands belong to the example stack in [Tactus-examples](https://github.com/AnthusAI/Tactus-examples) under `deploy/aws-cdk/`. You need an AWS account with credentials configured, Docker, Node.js and the AWS CDK CLI.

```bash
git clone https://github.com/AnthusAI/Tactus-examples
cd Tactus-examples/deploy/aws-cdk
python3 -m venv .venv && . .venv/bin/activate
pip install -r requirements.txt
cdk bootstrap
cdk deploy -c openai_secret_id=<name of a Secrets Manager secret holding your OpenAI key>
```

The stack packages the procedure with `tactus[aws-durable]` as a container image, creates the durable function with an alias named `live`, and creates an approval endpoint. It prints `FunctionName`, `FunctionQualifier`, `ApprovalEndpointUrl` and `ApprovalTokenSecretArn`.

**Start an execution.** Durable functions are invoked by version or alias, not the bare name.

```bash
aws lambda invoke \
  --function-name "<FunctionName>:live" \
  --invocation-type Event \
  --cli-binary-format raw-in-base64-out \
  --payload '{"topic": "the 2.0 release"}' \
  response.json

aws lambda list-durable-executions-by-function --function-name "<FunctionName>"
```

Invoking takes the version or alias, but listing takes the bare function name and rejects an alias ("Cannot filter by alias"). To list the executions of one version, pass `--function-name <name> --qualifier <version number>`.

**Approve.** The approval request, with its `callback_id`, is logged as a `Durable approval requested` line. Answer it through the endpoint, using the bearer token from the secret named by `ApprovalTokenSecretArn`:

```bash
curl -X POST "<ApprovalEndpointUrl>/callbacks/<callback_id>" \
  -H "authorization: Bearer <token>" \
  -H "content-type: application/json" \
  -d '{"approved": true}'
```

You do not need the endpoint. Complete the callback directly with the AWS CLI:

```bash
aws lambda send-durable-execution-callback-success \
  --callback-id <callback_id> \
  --cli-binary-format raw-in-base64-out \
  --result '{"approved": true}'
```

The function resumes, waits out the cooling-off time without compute, and finishes. Send `{"approved": false}` to reject. Doing nothing for 24 hours has the same effect, because of the example's `timeout` and `default`. To send each approval notice to your own channel instead, set `TACTUS_APPROVAL_HANDLER` to `package.module:callable`.

**Tear down.**

```bash
cdk destroy
```

Stop any running execution first with `aws lambda stop-durable-execution --durable-execution-arn <arn>`. Otherwise CloudFormation can fail deleting the function version and leave the stack in `DELETE_FAILED`.

**Options for every stack.** Pass these with `-c name=value`:

| Context option | Meaning |
| --- | --- |
| `stack_name_suffix` | Appended to every stack name, so you can run a second copy beside the first. Pass the same value to `cdk destroy`. |
| `bootstrap_qualifier` | The qualifier of a customized `cdk bootstrap --qualifier`. Without it the stacks use the default qualifier. |
| `stacks` | Limits which of the stacks are created. |
| `operator_policy_file` | A Dogwood operator policy file baked into the image. It needs a Tactus build whose Lambda handlers read `TACTUS_OPERATOR_POLICY_PATH` (Tactus PR 152). |

### Your own handler

The stack uses the ready-made entry point `tactus.adapters.aws_durable.lambda_handler.handler`. To deploy without CDK, create the function yourself:

- **Package it as a container image.** Tactus with its dependencies is larger than Lambda's zip limit. Start from `public.ecr.aws/lambda/python:3.13` (the example stack uses the Python 3.13 base), run `pip install "tactus[aws-durable]"`, copy in the `.tac` file, set `TACTUS_PROCEDURE_PATH` to it (a relative path resolves against `LAMBDA_TASK_ROOT`), and set the image command to the handler path above. The invocation event is the procedure input.
- **Turn durable execution on when you create the function.** Pass `--durable-config`, for example `--durable-config RetentionPeriodInDays=1,ExecutionTimeout=3600`, to `aws lambda create-function`. It is a creation-time setting of the function.
- **Publish a version and an alias.** A durable function is invoked by a version or an alias, never the bare name, so run `aws lambda publish-version` and `aws lambda create-alias --name live`.
- **Give the role what durable execution needs.** Attach the managed policy `AWSLambdaBasicDurableExecutionRolePolicy`, and allow `lambda:CheckpointDurableExecution` and `lambda:GetDurableExecutionState` on the function. To read the model key from Secrets Manager (below), also allow `secretsmanager:GetSecretValue` on the secret.

```dockerfile
FROM public.ecr.aws/lambda/python:3.13
RUN pip install "tactus[aws-durable]"
COPY procedure.tac ${LAMBDA_TASK_ROOT}/
ENV TACTUS_PROCEDURE_PATH=procedure.tac
CMD ["tactus.adapters.aws_durable.lambda_handler.handler"]
```

To send each approval notice to your own channel, set `TACTUS_APPROVAL_HANDLER` to `package.module:callable`; the callable receives an `ApprovalNotice`. To give every run an operator policy, copy a Dogwood policy file into the image and set `TACTUS_OPERATOR_POLICY_PATH` to it, resolved like `TACTUS_PROCEDURE_PATH`. A path that names no file stops the function instead of running without the policy.

**Model key from Secrets Manager.** Set `TACTUS_MODEL_KEY_SECRET_ID` to the name of a secret whose plain-text value is the OpenAI key. The handler reads it once per cold start into `OPENAI_API_KEY`, so the key is not in the function configuration. The CDK stack sets it from `-c openai_secret_id=<secret name>`. Create the secret without putting the key in your shell history, for example `aws secretsmanager create-secret --name tactus/openai-api-key --secret-string file:///dev/stdin`, then type or paste the key and end input.

```bash
pip install "tactus[aws-durable]"
```

## Limits you must plan for {#limits}

AWS limits durable executions, and none of these can be raised.

| Limit | Value |
| --- | --- |
| Durable operations in one execution | 30,000 |
| Total persisted data in one execution | 100 MB |
| Saved result of one step | 1 MB |
| Pause and resume requests in one execution | 1,000 |

Tactus does not yet roll a run over into a new execution when it reaches a limit. A run that goes past one fails and says which. Process long lists in batches, and keep step results small: return a summary or a reference, not a whole conversation. The adapter checks each result before saving and names the step and size if it is too big.

::band
## Next {#next}

- [Choosing a host](/choosing-a-host/): host, durability and reactive agents are three separate questions
- [Reactive agents from short runs](/reactive-agents/): the usual way to build an agent that answers events, where a single event's run can itself be durable
- [AgentCore](/agentcore/): the default AWS host for agent procedures, and the same procedure on another host
- [Reactive procedures](/reactive-procedures/): the always-on option, which can run as one long-lived durable execution
- [All hosts compared](/hosts/)
