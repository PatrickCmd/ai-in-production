#!/usr/bin/env bash
#
# lifecycle.sh - Orchestrates the full lifecycle for an AgentCore agent.
#
# Phases:
#   local     -> run locally and send a test request
#   configure -> agentcore configure -e <entrypoint>
#   launch    -> agentcore launch (deploy to AWS)
#   invoke    -> agentcore invoke with a test prompt
#   destroy   -> agentcore destroy --force --delete-ecr-repo
#
# Defaults run all phases in order: configure -> launch -> invoke.
#
# Usage:
#   ./lifecycle.sh                                       # configure + launch + invoke (looper.py)
#   ./lifecycle.sh -e first.py                           # same, for first.py
#   ./lifecycle.sh -s local -e first.py                  # local smoke test only
#   ./lifecycle.sh -s configure -s launch -s invoke      # pick specific phases
#   ./lifecycle.sh -s destroy -a looper                  # destroy only
#   ./lifecycle.sh -e first.py -q "Use your tool to calculate sqrt(1234567)"

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"
# shellcheck source=_common.sh
source "${SCRIPT_DIR}/_common.sh"

ENTRYPOINT="${DEFAULT_AGENT_ENTRYPOINT}"
AGENT_NAME=""
PROMPT="${DEFAULT_PROMPT}"
PHASES=()

usage() {
  cat <<EOF
Usage: $(basename "$0") [-e entrypoint.py] [-a agent_name] [-q prompt]
                        [-s phase]... [-p profile] [-r region] [-h]

  -e   Python entrypoint file           (default: ${DEFAULT_AGENT_ENTRYPOINT})
  -a   Agent name (for launch/invoke/destroy, inferred from entrypoint otherwise)
  -q   Prompt used for invoke/local     (default: "${DEFAULT_PROMPT}")
  -s   Phase to run; repeatable. Valid: local, configure, launch, invoke, destroy
       Default phases: configure launch invoke
  -p   AWS CLI profile                  (default: ${AWS_PROFILE})
  -r   AWS region                       (default: ${AWS_REGION})
  -h   Show this help

Examples:
  $(basename "$0")
  $(basename "$0") -e first.py
  $(basename "$0") -s local -e first.py -q "Hello"
  $(basename "$0") -s destroy -a first
  $(basename "$0") -s configure -s launch -e looper.py
EOF
}

while getopts ":e:a:q:s:p:r:h" opt; do
  case "${opt}" in
    e) ENTRYPOINT="${OPTARG}" ;;
    a) AGENT_NAME="${OPTARG}" ;;
    q) PROMPT="${OPTARG}" ;;
    s) PHASES+=("${OPTARG}") ;;
    p) export AWS_PROFILE="${OPTARG}" ;;
    r) export AWS_REGION="${OPTARG}"; export AWS_DEFAULT_REGION="${OPTARG}" ;;
    h) usage; exit 0 ;;
    \?) err "Unknown option: -${OPTARG}"; usage; exit 1 ;;
    :)  err "Option -${OPTARG} requires an argument."; usage; exit 1 ;;
  esac
done

if [[ ${#PHASES[@]} -eq 0 ]]; then
  PHASES=(configure launch invoke)
fi

if [[ -z "${AGENT_NAME}" ]]; then
  AGENT_NAME="${ENTRYPOINT%.py}"
fi

ensure_profile
print_context
log "Entrypoint : ${ENTRYPOINT}"
log "Agent      : ${AGENT_NAME}"
log "Prompt     : ${PROMPT}"
log "Phases     : ${PHASES[*]}"

run_phase() {
  local phase="$1"
  case "${phase}" in
    local)
      log "=== PHASE: local ==="
      "${SCRIPT_DIR}/run-local.sh" -e "${ENTRYPOINT}" -t "${PROMPT}"
      ;;
    configure)
      log "=== PHASE: configure ==="
      "${SCRIPT_DIR}/configure.sh" -e "${ENTRYPOINT}"
      ;;
    launch)
      log "=== PHASE: launch ==="
      "${SCRIPT_DIR}/launch.sh" -a "${AGENT_NAME}"
      ;;
    invoke)
      log "=== PHASE: invoke ==="
      "${SCRIPT_DIR}/invoke.sh" -a "${AGENT_NAME}" "${PROMPT}"
      ;;
    destroy)
      log "=== PHASE: destroy ==="
      "${SCRIPT_DIR}/destroy.sh" -a "${AGENT_NAME}"
      ;;
    *)
      err "Unknown phase: ${phase}"; exit 1 ;;
  esac
}

for phase in "${PHASES[@]}"; do
  run_phase "${phase}"
done

ok "Lifecycle complete: ${PHASES[*]}"
