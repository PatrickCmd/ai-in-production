#!/usr/bin/env bash
#
# configure.sh - Run `agentcore configure` for an entrypoint file.
#
# Usage:
#   ./configure.sh                      # uses defaults (looper.py, aiengineer, us-east-1)
#   ./configure.sh -e first.py
#   ./configure.sh -e looper.py -r us-west-2 -p aiengineer
#   ./configure.sh -e first.py -- --extra-flag       # pass-through flags after --
#
# Defaults can also be overridden via env:
#   AWS_PROFILE, AWS_REGION, DEFAULT_AGENT_ENTRYPOINT

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"
# shellcheck source=_common.sh
source "${SCRIPT_DIR}/_common.sh"

ENTRYPOINT="${DEFAULT_AGENT_ENTRYPOINT}"

usage() {
  cat <<EOF
Usage: $(basename "$0") [-e entrypoint.py] [-p profile] [-r region] [-h] [-- extra-agentcore-flags]

  -e   Python entrypoint file (relative to finale/)   (default: ${DEFAULT_AGENT_ENTRYPOINT})
  -p   AWS CLI profile                                (default: ${AWS_PROFILE})
  -r   AWS region                                     (default: ${AWS_REGION})
  -h   Show this help

Examples:
  $(basename "$0") -e first.py
  $(basename "$0") -e looper.py -r us-west-2
EOF
}

while getopts ":e:p:r:h" opt; do
  case "${opt}" in
    e) ENTRYPOINT="${OPTARG}" ;;
    p) export AWS_PROFILE="${OPTARG}" ;;
    r) export AWS_REGION="${OPTARG}"; export AWS_DEFAULT_REGION="${OPTARG}" ;;
    h) usage; exit 0 ;;
    \?) err "Unknown option: -${OPTARG}"; usage; exit 1 ;;
    :)  err "Option -${OPTARG} requires an argument."; usage; exit 1 ;;
  esac
done
shift $((OPTIND - 1))

if [[ ! -f "${FINALE_DIR}/${ENTRYPOINT}" ]]; then
  err "Entrypoint '${ENTRYPOINT}' not found in ${FINALE_DIR}"
  exit 1
fi

ensure_profile
print_context
log "Entrypoint: ${ENTRYPOINT}"

log "Running: agentcore configure -e ${ENTRYPOINT} --region ${AWS_REGION} $*"
agentcore configure -e "${ENTRYPOINT}" --region "${AWS_REGION}" "$@"

ok "Configuration complete. See ${FINALE_DIR}/.bedrock_agentcore.yaml"
