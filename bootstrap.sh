#!/usr/bin/env bash
set -Eeuo pipefail

# This file is intentionally safe to publish separately. It contains no
# application source, private key, token, or private repository content.
readonly APP_NAME="bpm-switch"
readonly CONFIG_ROOT="/etc/${APP_NAME}"
readonly DEPLOY_KEY="${CONFIG_ROOT}/deploy_key"
readonly KNOWN_HOSTS="${CONFIG_ROOT}/known_hosts"
readonly DEFAULT_REPO="git@github.com:amir76yavari/payment-switch.git"

REPO_URL="${BPM_SWITCH_REPO:-${DEFAULT_REPO}}"
BRANCH="${BPM_SWITCH_BRANCH:-main}"
TEMP_DIR=""

cleanup() {
  [[ -n "${TEMP_DIR}" ]] && rm -rf "${TEMP_DIR}"
}
trap cleanup EXIT

die() {
  echo "ERROR: $*" >&2
  exit 1
}

[[ "${EUID}" -eq 0 ]] || die "Run through sudo, for example: curl ... | sudo bash"
[[ "${REPO_URL}" =~ ^git@github\.com:[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+\.git$ ]] ||
  die "BPM_SWITCH_REPO must be a GitHub SSH URL"
[[ "${BRANCH}" =~ ^[A-Za-z0-9._/-]+$ ]] || die "Invalid BPM_SWITCH_BRANCH"

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends \
  ca-certificates git openssh-client

install -d -m 0700 "${CONFIG_ROOT}"

if [[ ! -f "${DEPLOY_KEY}" ]]; then
  ssh-keygen -q -t ed25519 -N "" -C "bpm-switch-production" -f "${DEPLOY_KEY}"
  chmod 0600 "${DEPLOY_KEY}"
  echo
  echo "A read-only deploy key was generated."
  echo
  echo "1. Open the private repository on GitHub."
  echo "2. Go to Settings -> Deploy keys -> Add deploy key."
  echo "3. Paste the key below and leave 'Allow write access' OFF."
  echo
  cat "${DEPLOY_KEY}.pub"
  echo
  echo "After adding it, run the same installation command again."
  exit 0
fi

if ! ssh-keygen -F github.com -f "${KNOWN_HOSTS}" >/dev/null 2>&1; then
  ssh-keyscan -H github.com >> "${KNOWN_HOSTS}" 2>/dev/null
fi
[[ -s "${KNOWN_HOSTS}" ]] || die "Could not obtain GitHub SSH host keys"
chmod 0644 "${KNOWN_HOSTS}"

export GIT_SSH_COMMAND="ssh -i ${DEPLOY_KEY} -o IdentitiesOnly=yes -o UserKnownHostsFile=${KNOWN_HOSTS} -o StrictHostKeyChecking=yes"

echo "Checking read-only access to ${REPO_URL}..."
if ! git ls-remote --exit-code "${REPO_URL}" "refs/heads/${BRANCH}" >/dev/null 2>&1; then
  echo
  echo "GitHub has not accepted this deploy key for ${REPO_URL}, or branch '${BRANCH}' does not exist."
  echo "Add this public key under the private repository's Deploy keys, then retry:"
  echo
  cat "${DEPLOY_KEY}.pub"
  exit 2
fi

TEMP_DIR="$(mktemp -d -t bpm-switch-bootstrap.XXXXXXXX)"
echo "Cloning the private repository..."
git clone --quiet --branch "${BRANCH}" --single-branch "${REPO_URL}" "${TEMP_DIR}"

[[ -x "${TEMP_DIR}/install.sh" ]] || die "Private repository does not contain executable install.sh"
"${TEMP_DIR}/install.sh" --repo "${REPO_URL}" --branch "${BRANCH}"
