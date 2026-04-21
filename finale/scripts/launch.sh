#!/usr/bin/env bash
#
# launch.sh - Run `agentcore launch` to build and deploy an agent to Bedrock AgentCore.
#
# Usage:
#   ./launch.sh                         # launch default agent
#   ./launch.sh -a first                # target a specific agent from .bedrock_agentcore.yaml
#   ./launch.sh -l                      # local launch (run container locally)
#   ./launch.sh -p aiengineer -r us-east-1
#   ./launch.sh -- --extra-flag         # pass-through flags after --

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"
# shellcheck source=_common.sh
source "${SCRIPT_DIR}/_common.sh"

AGENT_NAME=""
LOCAL_MODE=false

usage() {
  cat <<EOF
Usage: $(basename "$0") [-a agent_name] [-l] [-p profile] [-r region] [-h] [-- extra-agentcore-flags]

  -a   Agent name defined in .bedrock_agentcore.yaml   (default: currently configured default_agent)
  -l   Launch locally (run container on this machine)
  -p   AWS CLI profile                                 (default: ${AWS_PROFILE})
  -r   AWS region                                      (default: ${AWS_REGION})
  -h   Show this help

Examples:
  $(basename "$0")                        # deploy the default agent to AWS
  $(basename "$0") -a first               # deploy the 'first' agent
  $(basename "$0") -l -a looper           # run 'looper' locally in a container
EOF
}

while getopts ":a:lp:r:h" opt; do
  case "${opt}" in
    a) AGENT_NAME="${OPTARG}" ;;
    l) LOCAL_MODE=true ;;
    p) export AWS_PROFILE="${OPTARG}" ;;
    r) export AWS_REGION="${OPTARG}"; export AWS_DEFAULT_REGION="${OPTARG}" ;;
    h) usage; exit 0 ;;
    \?) err "Unknown option: -${OPTARG}"; usage; exit 1 ;;
    :)  err "Option -${OPTARG} requires an argument."; usage; exit 1 ;;
  esac
done
shift $((OPTIND - 1))

ensure_profile
print_context

ARGS=()
if [[ -n "${AGENT_NAME}" ]]; then
  ARGS+=(--agent "${AGENT_NAME}")
  log "Agent: ${AGENT_NAME}"
fi
if ${LOCAL_MODE}; then
  ARGS+=(--local)
  log "Mode : local container"
else
  log "Mode : deployed (AWS)"
fi

log "Running: agentcore launch ${ARGS[*]} $*"
agentcore launch "${ARGS[@]}" "$@"

ok "Launch complete."
