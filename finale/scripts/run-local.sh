#!/usr/bin/env bash
#
# run-local.sh - Run the agent locally (uv run <entrypoint>) and optionally send a test request.
#
# By default, starts the local server in the foreground. Use -t to start it in the
# background, send a curl test request to /invocations, print the response, then stop it.
#
# Usage:
#   ./run-local.sh                              # foreground run of looper.py
#   ./run-local.sh -e first.py                  # foreground run of first.py
#   ./run-local.sh -t                           # start, test, stop (default prompt)
#   ./run-local.sh -t "What is 2+2?"            # start, test with custom prompt, stop
#   ./run-local.sh -e first.py -t "Ping"

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"
# shellcheck source=_common.sh
source "${SCRIPT_DIR}/_common.sh"

ENTRYPOINT="${DEFAULT_AGENT_ENTRYPOINT}"
TEST_MODE=false
PORT="${PORT:-8080}"

usage() {
  cat <<EOF
Usage: $(basename "$0") [-e entrypoint.py] [-t] [-p profile] [-r region] [-h] [prompt]

  -e   Python entrypoint file (relative to finale/)   (default: ${DEFAULT_AGENT_ENTRYPOINT})
  -t   Test mode: start server, send a curl request, print response, stop server
  -p   AWS CLI profile                                (default: ${AWS_PROFILE})
  -r   AWS region                                     (default: ${AWS_REGION})
  -h   Show this help

  prompt   Used only with -t                          (default: "${DEFAULT_PROMPT}")

Examples:
  $(basename "$0")                                 # run looper.py in foreground
  $(basename "$0") -e first.py                     # run first.py in foreground
  $(basename "$0") -t                              # quick smoke test then exit
  $(basename "$0") -e first.py -t "Hello there!"
EOF
}

while getopts ":e:tp:r:h" opt; do
  case "${opt}" in
    e) ENTRYPOINT="${OPTARG}" ;;
    t) TEST_MODE=true ;;
    p) export AWS_PROFILE="${OPTARG}" ;;
    r) export AWS_REGION="${OPTARG}"; export AWS_DEFAULT_REGION="${OPTARG}" ;;
    h) usage; exit 0 ;;
    \?) err "Unknown option: -${OPTARG}"; usage; exit 1 ;;
    :)  err "Option -${OPTARG} requires an argument."; usage; exit 1 ;;
  esac
done
shift $((OPTIND - 1))

PROMPT="${1:-${DEFAULT_PROMPT}}"

if [[ ! -f "${FINALE_DIR}/${ENTRYPOINT}" ]]; then
  err "Entrypoint '${ENTRYPOINT}' not found in ${FINALE_DIR}"
  exit 1
fi

require_cmd uv
ensure_profile
print_context
log "Entrypoint: ${ENTRYPOINT}"

if ! ${TEST_MODE}; then
  log "Starting local server (foreground). Ctrl-C to stop."
  log "Once running, in another terminal try:"
  log "  curl -X POST http://localhost:${PORT}/invocations -H 'Content-Type: application/json' -d '{\"prompt\":\"${PROMPT}\"}'"
  cd "${FINALE_DIR}"
  exec uv run "${ENTRYPOINT}"
fi

require_cmd curl

LOG_FILE="$(mktemp -t agentcore-local.XXXXXX.log)"
log "Starting local server (background). Logs: ${LOG_FILE}"

( cd "${FINALE_DIR}" && uv run "${ENTRYPOINT}" ) >"${LOG_FILE}" 2>&1 &
SERVER_PID=$!

cleanup() {
  if kill -0 "${SERVER_PID}" 2>/dev/null; then
    log "Stopping local server (pid ${SERVER_PID})..."
    kill "${SERVER_PID}" 2>/dev/null || true
    wait "${SERVER_PID}" 2>/dev/null || true
  fi
}
trap cleanup EXIT INT TERM

log "Waiting for http://localhost:${PORT} to be ready..."
for _ in $(seq 1 60); do
  if curl -fsS "http://localhost:${PORT}/ping" >/dev/null 2>&1 \
    || curl -fsS -o /dev/null -w '%{http_code}' "http://localhost:${PORT}/" 2>/dev/null | grep -qE '^(2|3|4)'; then
    break
  fi
  sleep 0.5
done

if ! kill -0 "${SERVER_PID}" 2>/dev/null; then
  err "Server exited before becoming ready. Last log lines:"
  tail -n 30 "${LOG_FILE}" >&2 || true
  exit 1
fi

ESCAPED_PROMPT="${PROMPT//\\/\\\\}"
ESCAPED_PROMPT="${ESCAPED_PROMPT//\"/\\\"}"
PAYLOAD="{\"prompt\": \"${ESCAPED_PROMPT}\"}"

log "POST http://localhost:${PORT}/invocations"
log "Payload: ${PAYLOAD}"
echo "----- response -----"
curl -sS -X POST "http://localhost:${PORT}/invocations" \
  -H "Content-Type: application/json" \
  -d "${PAYLOAD}" || err "curl failed"
echo
echo "--------------------"

ok "Test complete. Stopping server."
