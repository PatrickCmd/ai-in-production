#!/usr/bin/env bash
#
# invoke.sh - Invoke a deployed Bedrock AgentCore agent.
#
# Usage:
#   ./invoke.sh                                          # uses DEFAULT_PROMPT
#   ./invoke.sh "What is 2+2?"                           # custom prompt
#   ./invoke.sh -a first "Hello"                         # specify agent
#   ./invoke.sh -j '{"prompt":"Hi","other":"field"}'     # raw JSON payload

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"
# shellcheck source=_common.sh
source "${SCRIPT_DIR}/_common.sh"

AGENT_NAME=""
RAW_JSON=""

usage() {
  cat <<EOF
Usage: $(basename "$0") [-a agent_name] [-j raw_json] [-p profile] [-r region] [-h] [prompt]

  -a   Agent name from .bedrock_agentcore.yaml   (default: currently configured default_agent)
  -j   Raw JSON payload (overrides prompt arg)
  -p   AWS CLI profile                           (default: ${AWS_PROFILE})
  -r   AWS region                                (default: ${AWS_REGION})
  -h   Show this help

  prompt   Positional argument used as {"prompt": "<prompt>"}  (default: "${DEFAULT_PROMPT}")

Examples:
  $(basename "$0") "Use your tool to calculate sqrt(1234567)"
  $(basename "$0") -a looper "A train leaves Boston at 2 pm..."
  $(basename "$0") -j '{"prompt":"Hi","context":"demo"}'
EOF
}

while getopts ":a:j:p:r:h" opt; do
  case "${opt}" in
    a) AGENT_NAME="${OPTARG}" ;;
    j) RAW_JSON="${OPTARG}" ;;
    p) export AWS_PROFILE="${OPTARG}" ;;
    r) export AWS_REGION="${OPTARG}"; export AWS_DEFAULT_REGION="${OPTARG}" ;;
    h) usage; exit 0 ;;
    \?) err "Unknown option: -${OPTARG}"; usage; exit 1 ;;
    :)  err "Option -${OPTARG} requires an argument."; usage; exit 1 ;;
  esac
done
shift $((OPTIND - 1))

PROMPT="${1:-${DEFAULT_PROMPT}}"

if [[ -n "${RAW_JSON}" ]]; then
  PAYLOAD="${RAW_JSON}"
else
  # Escape double quotes and backslashes for safe JSON embedding.
  ESCAPED_PROMPT="${PROMPT//\\/\\\\}"
  ESCAPED_PROMPT="${ESCAPED_PROMPT//\"/\\\"}"
  PAYLOAD="{\"prompt\": \"${ESCAPED_PROMPT}\"}"
fi

ensure_profile
print_context

ARGS=()
if [[ -n "${AGENT_NAME}" ]]; then
  ARGS+=(--agent "${AGENT_NAME}")
  log "Agent  : ${AGENT_NAME}"
fi
log "Payload: ${PAYLOAD}"

agentcore invoke "${ARGS[@]}" "${PAYLOAD}"
