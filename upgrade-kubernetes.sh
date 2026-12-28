#!/usr/bin/env bash
# Usage: sudo bash upgrade-kubernetes.sh <exact APT package version> --yes
set -Eeuo pipefail
ROOT=$(cd "$(dirname "$0")" && pwd)
exec bash "$ROOT/operations/upgrade.sh" "$@"
