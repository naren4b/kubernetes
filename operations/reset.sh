#!/usr/bin/env bash
# Prerequisites: owned lab node, explicit --yes; does not terminate machine.
source "$(dirname "$0")/../lib/common.sh"
require_root; require_os; require_owned
[[ ${1:-} == --yes ]] || die "Reset destroys local cluster state; use --yes."
# Existing legacy ownership markers lack a role/user record.
owner=$LAB_USER
if [[ -f $LAB_STATE_DIR/kubeconfig.user ]]; then
  owner=$(cat "$LAB_STATE_DIR/kubeconfig.user")
fi
home=$(getent passwd "$owner" | cut -d: -f6)
if [[ -n $home && -f $LAB_STATE_DIR/kubeconfig.sha256 && -f $home/.kube/config ]]; then
  if [[ $(sha256sum "$home/.kube/config" | cut -d' ' -f1) == "$(cat "$LAB_STATE_DIR/kubeconfig.sha256")" ]]; then
    rm -f "$home/.kube/config"
  else
    echo "Modified kubeconfig preserved."
  fi
fi
systemctl start containerd
kubeadm reset --force --cri-socket "$CRI_SOCKET"
systemctl stop kubelet
rm -f /etc/cni/net.d/10-calico.conflist /etc/cni/net.d/calico-kubeconfig
rm -rf /var/lib/cni/networks/k8s-pod-network /var/lib/calico
while IFS= read -r iface; do
  [[ $iface =~ ^cali[0-9a-f]+$ || $iface == tunl0 || $iface == vxlan.calico || $iface == wireguard.cali ]] || continue
  ip link delete "$iface"
done < <(ip -o link show | awk -F': ' '{print $2}' | cut -d@ -f1)
rm -f "$LAB_STATE_DIR/owned" "$LAB_STATE_DIR/role" "$LAB_STATE_DIR/kubeconfig.sha256" "$LAB_STATE_DIR/kubeconfig.user"
echo "Local cluster reset. Packages, images, host settings and possible local volume data retained."
echo "Firewall rules may remain. No host-wide firewall flush. Reset other nodes separately."
