#!/usr/bin/env bash
# Greenfield prerequisite check and tools. No Make or Kubernetes required.
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

stage_main() (
  [[ $# -le 1 ]] || die "Usage: install.sh [control-plane|worker]"
  local role=${1:-control-plane}
  [[ $role == control-plane || $role == worker ]] || die "Invalid node role."
  require_root; require_os; fresh_node
  install_prerequisite_tools
  preflight "$role"
  echo '=== Host inspection ==='
  hostname
  uname -r
  free -h
  df -h /
  ip -br address
  ip route
  swapon --show
  if systemctl is-active --quiet docker; then
    echo 'Warning: Docker is active. Use a dedicated VM; later runtime changes may affect existing containers.'
  fi
  echo 'Prerequisites ready. Kubernetes has not been initialized.'
  if [[ $role == worker ]]; then
    echo 'Next: make worker (with the existing control-plane settings).'
  else
    echo 'Next: make install'
  fi
)
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  run_logged_stage "00-pre-check" "$0" "$@"
fi
