#!/usr/bin/env bash
set -euo pipefail

TART_HOME="${TART_HOME:-/Volumes/ci/tart}"
export TART_HOME
TART="/opt/homebrew/bin/tart"
BASE_IMAGE="${BASE_IMAGE:-ghcr.io/cirruslabs/macos-tahoe-xcode:latest}"
GOLDEN="${GOLDEN:-knossos-macos-26}"
DISK_GB="${DISK_GB:-}"
SSH_KEY="$HOME/.ssh/tart-runner-ed25519"
RUNNER_VERSION="${RUNNER_VERSION:-2.339.1}"
RUNNER_SHA256="${RUNNER_SHA256:-7858ee3f0b31047857e4d2a5ab1858ac57dc585152033cc3c806434376826962}"
RUNNER_URL="https://github.com/actions/runner/releases/download/v${RUNNER_VERSION}/actions-runner-osx-arm64-${RUNNER_VERSION}.tar.gz"

test -d "$TART_HOME" || { echo "error: $TART_HOME does not exist" >&2; exit 1; }
test -x "$TART" || { echo "error: $TART not installed (run darwin-refresh first)" >&2; exit 1; }

if [ ! -f "$SSH_KEY" ]; then
  mkdir -p -m 0700 "$HOME/.ssh"
  /usr/bin/ssh-keygen -t ed25519 -N "" -C "knossos-tart-runner" -f "$SSH_KEY"
fi

if "$TART" list --format json | /usr/bin/grep -q "\"Name\" *: *\"$GOLDEN\""; then
  echo ">> Golden VM '$GOLDEN' already exists in $TART_HOME; skipping clone"
else
  echo ">> Cloning $BASE_IMAGE -> $GOLDEN"
  "$TART" clone "$BASE_IMAGE" "$GOLDEN"
fi
SET_ARGS=(--cpu 8 --memory 16384)
if [ -n "$DISK_GB" ]; then
  SET_ARGS+=(--disk-size "$DISK_GB")
fi
"$TART" set "$GOLDEN" "${SET_ARGS[@]}"

echo ">> Booting $GOLDEN to inject SSH key and actions-runner v${RUNNER_VERSION}"
"$TART" run --no-graphics "$GOLDEN" &
RUN_PID=$!
cleanup() {
  "$TART" stop "$GOLDEN" --timeout 15 >/dev/null 2>&1 || true
  wait "$RUN_PID" >/dev/null 2>&1 || true
}
trap cleanup EXIT

IP=""
for _ in $(seq 1 60); do
  IP="$("$TART" ip "$GOLDEN" 2>/dev/null || true)"
  if [ -n "$IP" ]; then
    break
  fi
  sleep 2
done
test -n "$IP" || { echo "error: timed out waiting for $GOLDEN IP" >&2; exit 1; }

echo ">> Waiting for SSH on $IP (default Cirrus image password is 'admin')"
PUBKEY_B64="$(base64 < "${SSH_KEY}.pub" | tr -d '\n')"
/usr/bin/ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectionAttempts=15 -o ConnectTimeout=5 "admin@$IP" bash -s -- "$PUBKEY_B64" "$RUNNER_URL" "$RUNNER_SHA256" <<'REMOTE'
set -euo pipefail
PUBKEY="$(printf '%s' "$1" | base64 --decode)"
RUNNER_URL="$2"
RUNNER_SHA256="$3"
mkdir -p -m 0700 "$HOME/.ssh"
touch "$HOME/.ssh/authorized_keys"
chmod 0600 "$HOME/.ssh/authorized_keys"
/usr/bin/grep -vxF "ssh-ed25519" "$HOME/.ssh/authorized_keys" > "$HOME/.ssh/authorized_keys.tmp" || true
mv "$HOME/.ssh/authorized_keys.tmp" "$HOME/.ssh/authorized_keys"
chmod 0600 "$HOME/.ssh/authorized_keys"
/usr/bin/grep -qxF "$PUBKEY" "$HOME/.ssh/authorized_keys" || printf '%s\n' "$PUBKEY" >> "$HOME/.ssh/authorized_keys"

mkdir -p "$HOME/actions-runner"
cd "$HOME/actions-runner"
curl -fL --proto '=https' --proto-redir '=https' --tlsv1.2 -o runner.tar.gz -- "$RUNNER_URL"
ACTUAL="$(shasum -a 256 runner.tar.gz | awk '{print $1}')"
if [ "$ACTUAL" != "$RUNNER_SHA256" ]; then
  echo "error: sha256 mismatch (got $ACTUAL, want $RUNNER_SHA256)" >&2
  exit 1
fi
tar -xzf runner.tar.gz
rm -f runner.tar.gz
REMOTE

echo ">> Ensuring Xcode license/first-launch inside VM"
/usr/bin/ssh -i "$SSH_KEY" -o IdentitiesOnly=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null "admin@$IP" bash -s <<'REMOTE'
set -euo pipefail
xcodebuild -version
sudo xcodebuild -license accept || true
sudo xcodebuild -runFirstLaunch || true
REMOTE

echo ">> Done! Golden VM '$GOLDEN' is ready in $TART_HOME (no GUI install needed)."
echo ">> Test later with: TART_HOME=$TART_HOME $TART list"
