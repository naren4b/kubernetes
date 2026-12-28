#!/usr/bin/env bash
# Prerequisites: prepared worker, control-plane hostname, matching package version.
# Join secrets are entered interactively rather than supplied in shell history.
source "$(dirname "$0")/../lib/common.sh"
require_root; require_os; fresh_node; need kubeadm
check_network worker
[[ -t 0 ]] || die "Run interactively to enter the short-lived join token and CA hash."
read -rsp "Bootstrap token: " token; echo
read -rp "Discovery CA hash (sha256:...): " hash
[[ $token =~ ^[a-z0-9]{6}\.[a-z0-9]{16}$ && $hash =~ ^sha256:[a-f0-9]{64}$ ]] || die "Invalid join credentials."
# A temporary root-only config avoids placing the token on the command line.
tmp=$(mktemp)
trap 'rm -f "$tmp"; unset token hash' EXIT
cat >"$tmp" <<CONFIG
apiVersion: kubeadm.k8s.io/v1beta4
kind: JoinConfiguration
discovery:
  bootstrapToken:
    apiServerEndpoint: "$API_SERVER_HOSTNAME:$API_SERVER_PORT"
    token: "$token"
    caCertHashes:
    - "$hash"
nodeRegistration:
  name: "$NODE_NAME"
  criSocket: "$CRI_SOCKET"
  kubeletExtraArgs:
  - name: node-ip
    value: "$NODE_IP"
CONFIG
unset token hash
kubeadm config validate --config "$tmp"
mark_owned worker
kubeadm join --config "$tmp"
echo "Joined. Verify node readiness from the control plane."
