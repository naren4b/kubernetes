#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

# Keep the DNS endpoint for local access and trust the matching IPv4 too.
api_server_sans() {
  local host=$1
  printf '  - "%s"\n' "$host"
  if [[ $host =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}\.nip\.io$ ]]; then
    printf '  - "%s"\n' "${host%.nip.io}"
  fi
}

stage_main() (
require_root; require_os; fresh_node; need kubeadm kubectl
validate_cni "$CNI" "$K8S_MINOR"
[[ $CLUSTER_MODE == single-node || $CLUSTER_MODE == multi-node ]] || die "Invalid CLUSTER_MODE."
[[ ! -e "$LAB_HOME/.kube/config" ]] || die "Existing user kubeconfig; move it aside explicitly."
check_network control-plane
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
cert_sans=$(api_server_sans "$API_SERVER_HOSTNAME")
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
$cert_sans
networking:
  podSubnet: "$POD_CIDR"
  serviceSubnet: "$SERVICE_CIDR"
---
apiVersion: kubelet.config.k8s.io/v1beta1
kind: KubeletConfiguration
serverTLSBootstrap: true
CONFIG
kubeadm config validate --config "$tmp"
mark_owned control-plane
printf '%s\n' "$CNI" >"$LAB_STATE_DIR/cni"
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
