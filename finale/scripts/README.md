# Finale AgentCore Lifecycle Scripts

Bash scripts that automate the end-to-end lifecycle of a Bedrock AgentCore agent for the `finale/` project: **IAM setup → local test → configure → launch → invoke → destroy**.

All scripts are thin wrappers around either `aws` CLI or `uv run agentcore <cmd>` and share defaults via `_common.sh`.

## Prerequisites

Install once:

- [AWS CLI v2](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html)
- [`uv`](https://docs.astral.sh/uv/) (the project uses a `uv` workspace in `finale/`)
- `curl`, `bash` 4+, `awk` (macOS/Linux default)
- Docker (required by `agentcore launch` when not using `--local`; CodeBuild path also works)

Configure two AWS profiles:

- `patrickcmd` — root/admin, used only by `setup-iam.sh` to create the IAM group, attach policies, and add the user.
- `aiengineer` — the IAM user that will actually run the agent commands.

```bash
aws configure --profile patrickcmd
aws configure --profile aiengineer
```

You also need Bedrock model access granted for whatever model ID you've put in `first.py` / `looper.py`. Opus must be invoked via cross-region inference profile (e.g. `us.anthropic.claude-opus-4-7`), not the raw foundation-model ID.

## Defaults

Defined in `_common.sh`. Override via env vars or per-script flags:

| Default | Value | Override |
|---|---|---|
| `AWS_PROFILE` | `aiengineer` | `-p <profile>` or `export AWS_PROFILE=...` |
| `AWS_REGION` | `us-east-1` | `-r <region>` or `export AWS_REGION=...` |
| `DEFAULT_AGENT_ENTRYPOINT` | `looper.py` | `-e <file>` |
| `DEFAULT_PROMPT` | `Hello can you hear me??` | `-q <prompt>` |

Every script accepts `-h` for inline help.

## Scripts

| Script | Purpose | Key flags |
|---|---|---|
| `_common.sh` | Shared helpers. **Sourced**, not executed. | — |
| `setup-iam.sh` | Create the `AgentAccess` IAM group, attach policies, add `aiengineer`. Runs under `patrickcmd`. | `-p patrickcmd`, `-u aiengineer`, `-g AgentAccess` |
| `run-local.sh` | `uv run <entrypoint>` locally; `-t` also sends a test curl. | `-e first.py`, `-t`, prompt as positional |
| `configure.sh` | `agentcore configure -e <entrypoint> --region <region>` | `-e`, `-r` |
| `launch.sh` | `agentcore launch` (deployed) or `-l` (local container) | `-a <agent>`, `-l` |
| `invoke.sh` | `agentcore invoke '{"prompt":"…"}'` | `-a <agent>`, `-j <raw-json>`, prompt positional |
| `destroy.sh` | `agentcore destroy --force --delete-ecr-repo`; optional full clean. | `-a <agent>` (repeatable), `--dry-run`, `--full` |
| `lifecycle.sh` | Orchestrates phases: `local`, `configure`, `launch`, `invoke`, `destroy`. | `-s <phase>` (repeatable), `-e`, `-a`, `-q` |

All scripts `cd` to `finale/` internally, so you can invoke them from any directory.

## Quick starts

### 0. One-time IAM setup (as root/admin)

```bash
cd finale/scripts
./setup-iam.sh                    # uses profile patrickcmd, user aiengineer
```

This creates the `AgentAccess` group, attaches:

- `AmazonBedrockFullAccess`
- `AWSCodeBuildAdminAccess`
- `BedrockAgentCoreFullAccess`

and adds `aiengineer` to it. After this, you enable the Bedrock model in the console, sign in as `aiengineer`, and toggle AgentCore Observability on.

### 1. Local smoke test

Foreground server (Ctrl-C to stop):

```bash
./run-local.sh -e first.py
```

Then from another terminal:

```bash
curl -X POST http://localhost:8080/invocations \
  -H "Content-Type: application/json" \
  -d '{"prompt": "Hello can you hear me??"}'
```

Or one-shot (start → curl → stop):

```bash
./run-local.sh -e first.py -t "Hello"
```

### 2. Configure + launch + invoke

Individually:

```bash
./configure.sh -e looper.py
./launch.sh -a looper
./invoke.sh -a looper "A train leaves Boston at 2 pm..."
```

Or chained with `lifecycle.sh`:

```bash
./lifecycle.sh                                        # default phases: configure launch invoke
./lifecycle.sh -e first.py -q "Ping"
./lifecycle.sh -e first.py -q "sqrt(1234567) please"
./lifecycle.sh -s configure -s launch -e looper.py    # skip invoke
./lifecycle.sh -s local -e first.py -q "Hi"           # local smoke test only
```

### 3. Teardown

Preview everything that would be deleted:

```bash
./destroy.sh --dry-run
```

Destroy one agent (removes AgentCore Runtime + ECR repo):

```bash
./destroy.sh -a first
```

Destroy **all** agents listed in `.bedrock_agentcore.yaml`:

```bash
./destroy.sh
```

Full nuke — also removes non-auto-created IAM roles and the CodeBuild source S3 bucket referenced in the YAML (do this when you're completely done with the project):

```bash
./destroy.sh --full
```

Via the orchestrator:

```bash
./lifecycle.sh -s destroy -a first
```

## What `destroy` actually cleans up

Default (`./destroy.sh`):

- AgentCore Runtime endpoint and agent
- ECR repository + images (`--delete-ecr-repo` is always passed)
- CodeBuild project
- AgentCore Memory resources
- IAM execution role **only if it was auto-created** by the toolkit

With `--full`:

- Everything above, **plus** any IAM roles referenced in `.bedrock_agentcore.yaml` (detaches managed/inline policies first)
- The `bedrock-agentcore-codebuild-sources-<account>-<region>` S3 bucket

Verify:

```bash
aws --profile aiengineer --region us-east-1 bedrock-agentcore-control list-agent-runtimes
aws --profile aiengineer --region us-east-1 ecr describe-repositories \
  --query 'repositories[?contains(repositoryName, `bedrock-agentcore`)].repositoryName'
aws --profile aiengineer --region us-east-1 codebuild list-projects \
  --query "projects[?contains(@, 'bedrock-agentcore')]"
```

## Environment override examples

```bash
export AWS_PROFILE=aiengineer
export AWS_REGION=us-east-1
./lifecycle.sh                              # uses exported values

AWS_REGION=us-west-2 ./configure.sh -e first.py      # one-shot override

./destroy.sh -p another-profile -r us-west-2 -a looper
```

## Typical end-to-end session

```bash
cd finale/scripts

# 0. IAM (once)
./setup-iam.sh

# 1. Local smoke test
./run-local.sh -e first.py -t "Hello"

# 2. Deploy + invoke
./lifecycle.sh -e first.py -q "Hello can you hear me??"

# 3. Iterate: swap entrypoint and relaunch
./configure.sh -e looper.py
./launch.sh -a looper
./invoke.sh -a looper "A train leaves Boston at 2 pm..."

# 4. Done for now
./destroy.sh --dry-run
./destroy.sh --full
```

## Troubleshooting

- **`NoCredentialsError: Unable to locate credentials`** — set `AWS_PROFILE=aiengineer` or pass `-p aiengineer`. Local `uv run` doesn't pick up `~/.aws/credentials` profiles unless `AWS_PROFILE` is set.
- **`Invocation of model ID ... with on-demand throughput isn't supported`** — the model ID in your agent code requires a cross-region inference profile. Prefix with `us.` (e.g. `us.anthropic.claude-opus-4-7`). Verify with:
  ```bash
  aws --profile aiengineer --region us-east-1 bedrock list-inference-profiles \
    --query 'inferenceProfileSummaries[?contains(inferenceProfileId, `anthropic`)].[inferenceProfileId,status]' --output table
  ```
- **`ResourceNotFoundException ... marked by provider as Legacy`** — you're calling a deprecated Claude model. Update `model_id` in your entrypoint to an active inference profile.
- **`destroy` leaves IAM roles behind** — expected when `execution_role_auto_create: false` in the YAML. Pass `--full` to remove them explicitly.
- **`./script.sh: Permission denied`** — `chmod +x finale/scripts/*.sh`.

## File layout

```
finale/
├── first.py, looper.py
├── pyproject.toml, uv.lock
├── .bedrock_agentcore.yaml            # created by configure.sh
└── scripts/
    ├── _common.sh                     # shared helpers (sourced)
    ├── setup-iam.sh                   # one-time IAM bootstrap
    ├── run-local.sh                   # local server + optional curl test
    ├── configure.sh                   # agentcore configure
    ├── launch.sh                      # agentcore launch
    ├── invoke.sh                      # agentcore invoke
    ├── destroy.sh                     # agentcore destroy + optional full clean
    ├── lifecycle.sh                   # orchestrates the phases
    └── README.md                      # this file
```
