#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

stage_main() (
ROLE=${1:-control-plane}
[[ $ROLE == control-plane || $ROLE == worker ]] || die "Invalid node role."
require_root; require_os; fresh_node
install_prerequisite_tools
preflight "$ROLE"
swapoff -a
if [[ ! -e /etc/fstab.k8s-lab.bak ]]; then
  cp -a /etc/fstab /etc/fstab.k8s-lab.bak
fi
sed -i '/^[[:space:]]*#/! { /[[:space:]]swap[[:space:]]/ s/^/# /; }' /etc/fstab
cat >/etc/modules-load.d/k8s-lab.conf <<'MODULES'
overlay
br_netfilter
MODULES
modprobe overlay
modprobe br_netfilter
cat >/etc/sysctl.d/99-k8s-lab.conf <<'SYSCTL'
net.bridge.bridge-nf-call-iptables = 1
net.bridge.bridge-nf-call-ip6tables = 1
net.ipv4.ip_forward = 1
SYSCTL
sysctl --system
)
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  run_logged_stage "01-prepare-os" "$0" "$@"
fi
