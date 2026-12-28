#!/usr/bin/env bash
# Compatibility entrypoint. Legacy install/reinstall still include local-path.
set -Eeuo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
ACTION=${1:-install}
bash "$ROOT/bootstrap/cluster.sh" "$@"
case "$ACTION" in install|reinstall) bash "$ROOT/addons/storage.sh" ;; esac
