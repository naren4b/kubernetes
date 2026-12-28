#!/usr/bin/env bash
# Compatibility entrypoint for the original Bash completion and Helm setup.
set -Eeuo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
bash "$ROOT/addons/cli.sh"
if [[ $EUID == 0 ]]; then
  bash "$ROOT/addons/helm.sh"
else
  sudo bash "$ROOT/addons/helm.sh"
fi
