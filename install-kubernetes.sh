#!/usr/bin/env bash
# Default: install the single-node Kubernetes base on an existing Ubuntu host.
set -Eeuo pipefail
ROOT=$(cd "$(dirname "$0")" && pwd)
exec bash "$ROOT/bootstrap/cluster.sh" "$@"
