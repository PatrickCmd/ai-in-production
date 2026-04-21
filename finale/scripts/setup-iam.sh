#!/usr/bin/env bash
#
# setup-iam.sh
#
# Automates the IAM setup for the AWS Bedrock AgentCore finale:
#   1. Create an IAM user group called "AgentAccess" (if missing)
#   2. Attach the required managed policies to the group:
#        - AmazonBedrockFullAccess
#        - AWSCodeBuildAdminAccess
#        - BedrockAgentCoreFullAccess
#   3. Add the IAM user "aiengineer" to that group
#
# Usage:
#   ./setup-iam.sh                 # uses defaults
#   ./setup-iam.sh -u myuser       # override IAM user
#   ./setup-iam.sh -g MyGroup      # override group name
#   ./setup-iam.sh -p awsprofile   # override AWS profile
#
# Requires: awscli v2, jq (optional, used for prettier output if present)

set -euo pipefail

AWS_PROFILE_DEFAULT="patrickcmd"
IAM_USER_DEFAULT="aiengineer"
GROUP_NAME_DEFAULT="AgentAccess"

POLICIES=(
  "arn:aws:iam::aws:policy/AmazonBedrockFullAccess"
  "arn:aws:iam::aws:policy/AWSCodeBuildAdminAccess"
  "arn:aws:iam::aws:policy/BedrockAgentCoreFullAccess"
)

AWS_PROFILE="${AWS_PROFILE_DEFAULT}"
IAM_USER="${IAM_USER_DEFAULT}"
GROUP_NAME="${GROUP_NAME_DEFAULT}"

usage() {
  cat <<EOF
Usage: $(basename "$0") [-p aws_profile] [-u iam_user] [-g group_name] [-h]

  -p   AWS CLI profile to use              (default: ${AWS_PROFILE_DEFAULT})
  -u   IAM user to add to the group        (default: ${IAM_USER_DEFAULT})
  -g   IAM group name to create/use        (default: ${GROUP_NAME_DEFAULT})
  -h   Show this help message
EOF
}

while getopts ":p:u:g:h" opt; do
  case "${opt}" in
    p) AWS_PROFILE="${OPTARG}" ;;
    u) IAM_USER="${OPTARG}" ;;
    g) GROUP_NAME="${OPTARG}" ;;
    h) usage; exit 0 ;;
    \?) echo "Unknown option: -${OPTARG}" >&2; usage; exit 1 ;;
    :)  echo "Option -${OPTARG} requires an argument." >&2; usage; exit 1 ;;
  esac
done

log()  { printf "\033[1;34m[INFO]\033[0m  %s\n" "$*"; }
ok()   { printf "\033[1;32m[ OK ]\033[0m  %s\n" "$*"; }
warn() { printf "\033[1;33m[WARN]\033[0m  %s\n" "$*"; }
err()  { printf "\033[1;31m[FAIL]\033[0m  %s\n" "$*" >&2; }

aws_cli() {
  aws --profile "${AWS_PROFILE}" "$@"
}

require_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    err "Required command '$1' not found in PATH."
    exit 1
  fi
}

require_cmd aws

log "Verifying AWS credentials for profile '${AWS_PROFILE}'..."
if ! CALLER_JSON=$(aws_cli sts get-caller-identity --output json 2>/dev/null); then
  err "Unable to authenticate with profile '${AWS_PROFILE}'. Run 'aws configure --profile ${AWS_PROFILE}' first."
  exit 1
fi
ACCOUNT_ID=$(printf "%s" "${CALLER_JSON}" | sed -n 's/.*"Account": *"\([0-9]*\)".*/\1/p')
CALLER_ARN=$(printf "%s" "${CALLER_JSON}" | sed -n 's/.*"Arn": *"\([^"]*\)".*/\1/p')
ok "Authenticated as ${CALLER_ARN} (Account: ${ACCOUNT_ID})"

log "Checking that IAM user '${IAM_USER}' exists..."
if ! aws_cli iam get-user --user-name "${IAM_USER}" >/dev/null 2>&1; then
  err "IAM user '${IAM_USER}' does not exist in account ${ACCOUNT_ID}. Create it first or pass -u <user>."
  exit 1
fi
ok "IAM user '${IAM_USER}' exists."

log "Ensuring IAM group '${GROUP_NAME}' exists..."
if aws_cli iam get-group --group-name "${GROUP_NAME}" >/dev/null 2>&1; then
  ok "Group '${GROUP_NAME}' already exists."
else
  aws_cli iam create-group --group-name "${GROUP_NAME}" >/dev/null
  ok "Created group '${GROUP_NAME}'."
fi

log "Attaching managed policies to group '${GROUP_NAME}'..."
ATTACHED_JSON=$(aws_cli iam list-attached-group-policies \
  --group-name "${GROUP_NAME}" \
  --query "AttachedPolicies[].PolicyArn" \
  --output text 2>/dev/null || true)

for policy_arn in "${POLICIES[@]}"; do
  if printf "%s\n" "${ATTACHED_JSON}" | tr '\t' '\n' | grep -Fxq "${policy_arn}"; then
    ok "Policy already attached: ${policy_arn}"
    continue
  fi
  if aws_cli iam attach-group-policy \
      --group-name "${GROUP_NAME}" \
      --policy-arn "${policy_arn}" >/dev/null 2>&1; then
    ok "Attached policy: ${policy_arn}"
  else
    err "Failed to attach policy: ${policy_arn}"
    exit 1
  fi
done

log "Ensuring user '${IAM_USER}' is a member of group '${GROUP_NAME}'..."
GROUPS_OUTPUT=$(aws_cli iam list-groups-for-user \
  --user-name "${IAM_USER}" \
  --query "Groups[].GroupName" \
  --output text 2>/dev/null || true)

if printf "%s\n" "${GROUPS_OUTPUT}" | tr '\t' '\n' | grep -Fxq "${GROUP_NAME}"; then
  ok "User '${IAM_USER}' is already in group '${GROUP_NAME}'."
else
  aws_cli iam add-user-to-group \
    --group-name "${GROUP_NAME}" \
    --user-name "${IAM_USER}" >/dev/null
  ok "Added user '${IAM_USER}' to group '${GROUP_NAME}'."
fi

echo
log "Summary:"
printf "  Account     : %s\n" "${ACCOUNT_ID}"
printf "  Profile     : %s\n" "${AWS_PROFILE}"
printf "  Group       : %s\n" "${GROUP_NAME}"
printf "  User        : %s\n" "${IAM_USER}"
printf "  Policies    :\n"
for p in "${POLICIES[@]}"; do printf "    - %s\n" "$p"; done

echo
ok "IAM setup complete."
echo
warn "Remaining manual steps (cannot be automated via IAM APIs):"
cat <<'EOF'
  1. Enable Claude Sonnet 4 model access in Bedrock (us-west-2):
     AWS Console -> Bedrock -> Model access -> Request/Enable "Claude Sonnet 4"
  2. Sign in to the AWS Console as the IAM user (aiengineer), then:
     Bedrock AgentCore -> Observability -> Turn on (free tier is fine).
EOF
