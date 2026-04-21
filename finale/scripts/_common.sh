#!/usr/bin/env bash
#
# _common.sh - shared helpers for the AgentCore lifecycle scripts.
# Source this from other scripts, do not execute it directly.

set -euo pipefail

AWS_PROFILE_DEFAULT="${AWS_PROFILE_DEFAULT:-aiengineer}"
AWS_REGION_DEFAULT="${AWS_REGION_DEFAULT:-us-east-1}"
DEFAULT_AGENT_ENTRYPOINT="${DEFAULT_AGENT_ENTRYPOINT:-looper.py}"
DEFAULT_AGENT_NAME="${DEFAULT_AGENT_NAME:-looper}"
DEFAULT_PROMPT="${DEFAULT_PROMPT:-Hello can you hear me??}"

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"
FINALE_DIR="$(cd -- "${SCRIPT_DIR}/.." &>/dev/null && pwd)"

export AWS_PROFILE="${AWS_PROFILE:-${AWS_PROFILE_DEFAULT}}"
export AWS_REGION="${AWS_REGION:-${AWS_REGION_DEFAULT}}"
export AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-${AWS_REGION}}"

log()  { printf "\033[1;34m[INFO]\033[0m  %s\n" "$*"; }
ok()   { printf "\033[1;32m[ OK ]\033[0m  %s\n" "$*"; }
warn() { printf "\033[1;33m[WARN]\033[0m  %s\n" "$*"; }
err()  { printf "\033[1;31m[FAIL]\033[0m  %s\n" "$*" >&2; }

require_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    err "Required command '$1' not found in PATH."
    exit 1
  fi
}

aws_cli()     { aws --profile "${AWS_PROFILE}" --region "${AWS_REGION}" "$@"; }
agentcore()   { ( cd "${FINALE_DIR}" && uv run agentcore "$@" ); }

ensure_profile() {
  require_cmd aws
  if ! aws --profile "${AWS_PROFILE}" sts get-caller-identity >/dev/null 2>&1; then
    err "AWS profile '${AWS_PROFILE}' is not configured or has invalid credentials."
    err "Run: aws configure --profile ${AWS_PROFILE}"
    exit 1
  fi
}

print_context() {
  log "Profile : ${AWS_PROFILE}"
  log "Region  : ${AWS_REGION}"
  log "Dir     : ${FINALE_DIR}"
}
