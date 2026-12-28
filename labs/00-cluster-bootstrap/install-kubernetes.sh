#!/usr/bin/env bash
# Compatibility entrypoint for the minimal Kubernetes base.
set -Eeuo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
exec bash "$ROOT/bootstrap/cluster.sh" "$@"
