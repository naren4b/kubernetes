#!/usr/bin/env bash
# Prerequisites: healthy owned single-node cluster, backup, compatible CNI.
source "$(dirname "$0")/../lib/common.sh"
source "$LAB_ROOT/lib/packages.sh"
source "$LAB_ROOT/lib/upgrade-version.sh"
package=${1:-${UPGRADE_PACKAGE_VERSION}}
[[ $# == 2 && ${2:-} == --yes && -n $package ]] || die "Usage: upgrade-kubernetes.sh <exact APT package version> --yes"
require_root; require_os; require_api; need kubeadm kubectl jq curl gpg python3
[[ -f $LAB_STATE_DIR/role && $(cat "$LAB_STATE_DIR/role") == control-plane ]] || die "Upgrade requires an owned control plane."
nodes=$(k get nodes -o json)
node=$(jq -er '.items | select(length == 1) | .[0] | select(.metadata.labels | has("node-role.kubernetes.io/control-plane")) | select(.spec.unschedulable != true) | .metadata.name' <<<"$nodes") || die "Only one schedulable control-plane node is supported."
jq -e '.items[0].status.conditions | any(.type == "Ready" and .status == "True")' <<<"$nodes" >/dev/null || die "Node is not Ready."
current=$(k version -o json | jq -er '.serverVersion.gitVersion')
target=$(upgrade_target "$current" "$package")
# Refuse partial upgrades or mismatched packages before changing the repository.
installed=$(dpkg-query -W -f='${Version}' kubeadm)
for component in kubeadm kubelet kubectl; do
  [[ $(dpkg-query -W -f='${Version}' "$component") == "$installed" ]] || die "Package versions differ; resolve the partial upgrade first."
done
[[ $installed == "${current#v}-"* && $(kubeadm version -o short) == "$current" ]] || die "Current API and kubeadm versions differ."
[[ $(jq -r '.items[0].status.nodeInfo.kubeletVersion' <<<"$nodes") == "$current" ]] || die "Current kubelet and API versions differ."
[[ -f /etc/kubernetes/manifests/etcd.yaml ]] || die "External etcd is not supported."
k -n kube-system rollout status deployment/coredns --timeout="$WAIT_TIMEOUT"
k -n kube-system rollout status daemonset/kube-proxy --timeout="$WAIT_TIMEOUT"
k -n kube-system rollout status daemonset/calico-node --timeout="$WAIT_TIMEOUT"
k -n kube-system rollout status deployment/calico-kube-controllers --timeout="$WAIT_TIMEOUT"
echo "Upgrade $current to $target. Single-node workloads will be interrupted."
echo "Confirm a VM/data backup and target CNI compatibility before running this command."
# Check drain blockers without evicting workloads.
k drain "$node" --ignore-daemonsets --dry-run=server --timeout="$WAIT_TIMEOUT"
configure_kubernetes_repo "${target%.*}"
for component in kubeadm kubelet kubectl; do
  apt-cache madison "$component" | awk -v version="$package" '$3 == version {found=1} END {exit !found}' || die "Package unavailable: $component=$package"
done
# Kubeadm creates local etcd and manifest backups during apply.
apt-get install -y --allow-change-held-packages "kubeadm=$package"
apt-mark hold kubeadm
kubeadm upgrade plan "$target"
kubeadm upgrade apply "$target" --yes
k drain "$node" --ignore-daemonsets --timeout="$WAIT_TIMEOUT"
apt-get install -y --allow-change-held-packages "kubelet=$package" "kubectl=$package"
apt-mark hold kubelet kubectl
systemctl daemon-reload
systemctl restart kubelet
k wait --for="jsonpath={.status.nodeInfo.kubeletVersion}=$target" "node/$node" --timeout="$WAIT_TIMEOUT"
k wait --for=condition=Ready "node/$node" --timeout="$WAIT_TIMEOUT"
k uncordon "$node"
k -n kube-system rollout status deployment/coredns --timeout="$WAIT_TIMEOUT"
k -n kube-system rollout status daemonset/kube-proxy --timeout="$WAIT_TIMEOUT"
k -n kube-system rollout status daemonset/calico-node --timeout="$WAIT_TIMEOUT"
k -n kube-system rollout status deployment/calico-kube-controllers --timeout="$WAIT_TIMEOUT"
[[ $(k version -o json | jq -er '.serverVersion.gitVersion') == "$target" ]] || die "API version mismatch."
# Only refresh an unmodified kubeconfig owned by this installer.
if [[ -f $LAB_STATE_DIR/kubeconfig.user && -f $LAB_STATE_DIR/kubeconfig.sha256 ]]; then
  owner=$(cat "$LAB_STATE_DIR/kubeconfig.user")
  home=$(getent passwd "$owner" | cut -d: -f6)
  if [[ -n $home && -f $home/.kube/config && $(sha256sum "$home/.kube/config" | cut -d' ' -f1) == "$(cat "$LAB_STATE_DIR/kubeconfig.sha256")" ]]; then
    install -m 0600 -o "$owner" -g "$(id -gn "$owner")" "$ADMIN" "$home/.kube/config"
    sha256sum "$home/.kube/config" | cut -d' ' -f1 >"$LAB_STATE_DIR/kubeconfig.sha256"
  else
    echo "Existing user kubeconfig preserved; refresh manually if needed."
  fi
fi
bash "$LAB_ROOT/operations/status.sh"
echo "Upgrade complete. Use K8S_MINOR=${target%.*} for future reinstalls."
