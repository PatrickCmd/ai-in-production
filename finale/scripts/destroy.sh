#!/usr/bin/env bash
#
# destroy.sh - Tear down Bedrock AgentCore agents (and optional leftover resources).
#
# Default behavior:
#   - Runs `agentcore destroy --force --delete-ecr-repo` per specified agent.
#   - Does NOT delete pre-existing IAM roles or CodeBuild S3 source buckets.
#
# Use --full to also remove those leftover resources (for agents configured with
# execution_role_auto_create: false, destroy won't remove the role on its own).
#
# Usage:
#   ./destroy.sh                        # destroy ALL agents in .bedrock_agentcore.yaml
#   ./destroy.sh -a first               # destroy a single agent
#   ./destroy.sh -a first -a looper     # destroy multiple specific agents
#   ./destroy.sh --dry-run              # preview only
#   ./destroy.sh --full                 # also delete leftover IAM roles + CodeBuild S3 bucket
#   ./destroy.sh --dry-run --full

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"
# shellcheck source=_common.sh
source "${SCRIPT_DIR}/_common.sh"

AGENTS=()
DRY_RUN=false
FULL_CLEAN=false

usage() {
  cat <<EOF
Usage: $(basename "$0") [-a agent_name ...] [--dry-run] [--full] [-p profile] [-r region] [-h]

  -a, --agent       Agent name from .bedrock_agentcore.yaml (repeatable)
                    If omitted, destroys ALL agents listed in the file.
      --dry-run     Show what would be destroyed; do not execute destructive calls.
      --full        Also delete IAM roles referenced by the YAML and the CodeBuild
                    source bucket. Skipped by default because those may be shared.
  -p, --profile     AWS CLI profile                        (default: ${AWS_PROFILE})
  -r, --region      AWS region                             (default: ${AWS_REGION})
  -h, --help        Show this help

Examples:
  $(basename "$0") --dry-run
  $(basename "$0") -a looper --delete-ecr-repo
  $(basename "$0") --full
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -a|--agent)   AGENTS+=("$2"); shift 2 ;;
    --dry-run)    DRY_RUN=true; shift ;;
    --full)       FULL_CLEAN=true; shift ;;
    -p|--profile) export AWS_PROFILE="$2"; shift 2 ;;
    -r|--region)  export AWS_REGION="$2"; export AWS_DEFAULT_REGION="$2"; shift 2 ;;
    -h|--help)    usage; exit 0 ;;
    *) err "Unknown arg: $1"; usage; exit 1 ;;
  esac
done

ensure_profile
print_context

YAML="${FINALE_DIR}/.bedrock_agentcore.yaml"
if [[ ! -f "${YAML}" ]]; then
  err "No .bedrock_agentcore.yaml found in ${FINALE_DIR}. Nothing to destroy."
  exit 1
fi

if [[ ${#AGENTS[@]} -eq 0 ]]; then
  mapfile -t AGENTS < <(awk '
    /^agents:/ { in_agents=1; next }
    in_agents && /^[^[:space:]]/ { in_agents=0 }
    in_agents && /^  [A-Za-z0-9_-]+:/ {
      name=$1; sub(":","",name); print name
    }
  ' "${YAML}")
fi

if [[ ${#AGENTS[@]} -eq 0 ]]; then
  err "Could not determine any agents from ${YAML}"
  exit 1
fi

log "Agents to destroy: ${AGENTS[*]}"
${DRY_RUN} && warn "DRY RUN — no changes will be made"

for agent in "${AGENTS[@]}"; do
  log "---- ${agent} ----"
  if ${DRY_RUN}; then
    log "agentcore destroy --agent ${agent} --dry-run"
    agentcore destroy --agent "${agent}" --dry-run || warn "dry-run for ${agent} reported issues"
  else
    log "agentcore destroy --agent ${agent} --force --delete-ecr-repo"
    if ! agentcore destroy --agent "${agent}" --force --delete-ecr-repo; then
      warn "agentcore destroy failed for ${agent}; continuing."
    fi
  fi
done

if ! ${FULL_CLEAN}; then
  ok "Done. Pass --full to also remove IAM roles and the CodeBuild source bucket."
  exit 0
fi

log "Full clean: collecting IAM roles + S3 buckets referenced in ${YAML}"
mapfile -t ROLES < <(awk '
  /execution_role:[[:space:]]*arn:aws:iam/ {
    for (i=1;i<=NF;i++) if ($i ~ /^arn:aws:iam/) print $i
  }' "${YAML}" | awk -F'/' '{print $NF}' | sort -u)

mapfile -t BUCKETS < <(awk '
  /source_bucket:/ { print $2 }' "${YAML}" | sort -u)

log "Roles   : ${ROLES[*]:-<none>}"
log "Buckets : ${BUCKETS[*]:-<none>}"

for ROLE in "${ROLES[@]}"; do
  if [[ -z "${ROLE}" ]]; then continue; fi
  if ${DRY_RUN}; then
    log "[dry-run] would detach policies + delete IAM role: ${ROLE}"
    continue
  fi
  log "Cleaning IAM role: ${ROLE}"
  if ! aws_cli iam get-role --role-name "${ROLE}" >/dev/null 2>&1; then
    warn "Role ${ROLE} not found — skipping."
    continue
  fi
  aws_cli iam list-attached-role-policies --role-name "${ROLE}" \
    --query 'AttachedPolicies[].PolicyArn' --output text 2>/dev/null \
    | tr '\t' '\n' | grep -v '^$' | while read -r P; do
      aws_cli iam detach-role-policy --role-name "${ROLE}" --policy-arn "${P}" >/dev/null || true
    done
  aws_cli iam list-role-policies --role-name "${ROLE}" \
    --query 'PolicyNames' --output text 2>/dev/null \
    | tr '\t' '\n' | grep -v '^$' | while read -r N; do
      aws_cli iam delete-role-policy --role-name "${ROLE}" --policy-name "${N}" >/dev/null || true
    done
  aws_cli iam list-instance-profiles-for-role --role-name "${ROLE}" \
    --query 'InstanceProfiles[].InstanceProfileName' --output text 2>/dev/null \
    | tr '\t' '\n' | grep -v '^$' | while read -r IP; do
      aws_cli iam remove-role-from-instance-profile --instance-profile-name "${IP}" --role-name "${ROLE}" >/dev/null || true
    done
  if aws_cli iam delete-role --role-name "${ROLE}" 2>/dev/null; then
    ok "Deleted IAM role: ${ROLE}"
  else
    warn "Failed to delete IAM role: ${ROLE}"
  fi
done

for BUCKET in "${BUCKETS[@]}"; do
  if [[ -z "${BUCKET}" ]]; then continue; fi
  if ${DRY_RUN}; then
    log "[dry-run] would empty + delete S3 bucket: ${BUCKET}"
    continue
  fi
  log "Emptying S3 bucket: ${BUCKET}"
  aws_cli s3 rm "s3://${BUCKET}" --recursive >/dev/null 2>&1 || warn "Could not fully empty ${BUCKET}"
  if aws_cli s3api delete-bucket --bucket "${BUCKET}" 2>/dev/null; then
    ok "Deleted S3 bucket: ${BUCKET}"
  else
    warn "Failed to delete S3 bucket: ${BUCKET} (may have versioned objects or permissions issues)"
  fi
done

ok "Full cleanup finished."
log "Verify remaining resources:"
log "  aws --profile ${AWS_PROFILE} --region ${AWS_REGION} bedrock-agentcore-control list-agent-runtimes"
log "  aws --profile ${AWS_PROFILE} --region ${AWS_REGION} ecr describe-repositories --query 'repositories[?contains(repositoryName, \`bedrock-agentcore\`)].repositoryName'"
