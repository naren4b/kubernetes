#!/usr/bin/env bash
# Prerequisites: local kubeadm node; admin config on control plane.
source "$(dirname "$0")/../lib/common.sh"
require_root
systemctl is-active containerd kubelet || true
if [[ -f $ADMIN ]]; then
  k --request-timeout=10s get --raw='/readyz?verbose'
  k --request-timeout=10s get nodes -o wide
  k --request-timeout=10s get pods -A -o wide
else
  crictl ps || true
  echo "No local admin kubeconfig; verify cluster health from control plane."
fi
