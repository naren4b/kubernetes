#!/usr/bin/env bash
# Prerequisites: owned local node.
source "$(dirname "$0")/../lib/common.sh"
require_root; require_owned
systemctl restart containerd kubelet
if [[ -f $ADMIN ]]; then
  k wait --for=condition=Ready "node/$NODE_NAME" --timeout="$WAIT_TIMEOUT"
fi
bash "$LAB_ROOT/operations/status.sh"
