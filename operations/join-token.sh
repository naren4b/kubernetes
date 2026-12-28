#!/usr/bin/env bash
# Prerequisites: lab control plane. Output contains short-lived credentials.
source "$(dirname "$0")/../lib/common.sh"
require_root; require_api
[[ -t 1 ]] || die "Print join credentials only to a private terminal."
echo "Control-plane Kubernetes package: $(dpkg-query -W -f='${Version}' kubeadm)"
echo "Copy the token and CA hash privately to the worker; do not commit or publish them."
kubeadm token create --ttl "$JOIN_TOKEN_TTL" --print-join-command
