#!/usr/bin/env bash
# Read-only local diagnostics; report failures even if API is unavailable.
source "$(dirname "$0")/../lib/common.sh"
require_root
run() { printf '\n=== %s ===\n' "$*"; "$@" || echo "Check failed: $*"; }
echo 'Local diagnostics may contain sensitive host details. Redact before sharing.'
run systemctl --no-pager status containerd kubelet
run crictl ps -a
run ip -br addr
run ip route
run ss -ltn
run df -h
run free -m
if [[ -f $ADMIN ]]; then
  run k --request-timeout=10s get --raw='/readyz?verbose'
  run k --request-timeout=10s get nodes -o wide
  run k --request-timeout=10s get pods -A -o wide
  run k --request-timeout=10s get events -A --sort-by=.lastTimestamp
fi
echo 'For deeper local investigation: sudo journalctl -u kubelet -u containerd -n 100 --no-pager'
echo 'See docs/troubleshooting.md.'
