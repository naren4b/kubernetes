#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

stage_main() (
require_root; require_os; fresh_node; need kubeadm kubectl
[[ $CLUSTER_MODE == single-node || $CLUSTER_MODE == multi-node ]] || die "Invalid CLUSTER_MODE."
[[ ! -e "$LAB_HOME/.kube/config" ]] || die "Existing user kubeconfig; move it aside explicitly."
check_network control-plane
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
cat >"$tmp" <<CONFIG
apiVersion: kubeadm.k8s.io/v1beta4
kind: InitConfiguration
localAPIEndpoint:
  advertiseAddress: "$NODE_IP"
  bindPort: $API_SERVER_PORT
nodeRegistration:
  name: "$NODE_NAME"
  criSocket: "$CRI_SOCKET"
  kubeletExtraArgs:
  - name: node-ip
    value: "$NODE_IP"
---
apiVersion: kubeadm.k8s.io/v1beta4
kind: ClusterConfiguration
kubernetesVersion: "$(kubeadm version -o short)"
controlPlaneEndpoint: "$API_SERVER_HOSTNAME:$API_SERVER_PORT"
apiServer:
  certSANs:
  - "$API_SERVER_HOSTNAME"
networking:
  podSubnet: "$POD_CIDR"
  serviceSubnet: "$SERVICE_CIDR"
CONFIG
kubeadm config validate --config "$tmp"
mark_owned control-plane
configure_api_endpoint
kubeadm init --config "$tmp" --skip-token-print
install -d -m 0700 -o "$LAB_USER" -g "$(id -gn "$LAB_USER")" "$LAB_HOME/.kube"
install -m 0600 -o "$LAB_USER" -g "$(id -gn "$LAB_USER")" "$ADMIN" "$LAB_HOME/.kube/config"
printf '%s\n' "$LAB_USER" >"$LAB_STATE_DIR/kubeconfig.user"
sha256sum "$LAB_HOME/.kube/config" | cut -d' ' -f1 >"$LAB_STATE_DIR/kubeconfig.sha256"
if [[ $CLUSTER_MODE == single-node ]]; then
  k taint nodes "$NODE_NAME" node-role.kubernetes.io/control-plane:NoSchedule-
fi
)
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  run_logged_stage "04-control-plane" "$0" "$@"
fi
