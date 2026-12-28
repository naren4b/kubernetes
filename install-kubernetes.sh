#!/usr/bin/env bash
# Install a minimal kubeadm cluster on an existing Ubuntu machine.
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"


prepare_os() (
ROLE=${1:-control-plane}
[[ $ROLE == control-plane || $ROLE == worker ]] || die "Invalid node role."
preflight "$ROLE"
apt-get update
apt-get install -y ca-certificates curl gpg iproute2 iptables conntrack jq socat openssl
swapoff -a
cp -a --update=none /etc/fstab /etc/fstab.k8s-lab.bak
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

configure_containerd() (
require_root; require_os; fresh_node; need python3
if dpkg-query -W -f='${Status}' containerd.io 2>/dev/null | grep -qx 'install ok installed'; then
  apt-get install -y containerd.io
else
  apt-get install -y containerd
fi
install -d /etc/containerd
if [[ -f /etc/containerd/config.toml ]]; then
  cp -a --update=none /etc/containerd/config.toml /etc/containerd/config.toml.k8s-lab.bak
fi
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
containerd config default >"$tmp"
python3 - "$tmp" <<'PY'
from pathlib import Path
import sys, tomllib
p=Path(sys.argv[1])
s=p.read_text().replace('SystemdCgroup = false','SystemdCgroup = true')
d=tomllib.loads(s)
plugins=d['plugins']
cri=plugins.get('io.containerd.cri.v1.runtime',plugins.get('io.containerd.grpc.v1.cri'))
if cri is None or 'cri' in d.get('disabled_plugins',[]) or not cri['containerd']['runtimes']['runc']['options']['SystemdCgroup']:
    raise SystemExit('CRI with systemd cgroups is required')
p.write_text(s)
PY
install -m 0644 "$tmp" /etc/containerd/config.toml
systemctl enable --now containerd
systemctl restart containerd
systemctl is-active containerd
)

install_packages() (
require_root; require_os; fresh_node; need curl gpg jq
[[ $K8S_MINOR =~ ^v1\.[0-9]+$ ]] || die "Invalid K8S_MINOR."
systemctl is-active --quiet containerd
configure_kubernetes_repo "$K8S_MINOR"
installed=$(dpkg-query -W -f='${Version}' kubeadm 2>/dev/null || true)
version=${K8S_PACKAGE_VERSION:-$installed}
if [[ -z $version ]]; then
  version=$(apt-cache policy kubeadm | awk '/Candidate:/ && !found {print $2; found=1}')
fi
[[ $version == "${K8S_MINOR#v}".* ]] || die "Unexpected kubeadm package version: $version"
[[ -z $installed || $installed == "$version" ]] || die "Existing kubeadm differs; upgrade separately."
apt-get install -y "kubeadm=$version" "kubelet=$version" "kubectl=$version" cri-tools
need crictl
apt-mark hold kubeadm kubelet kubectl
systemctl enable kubelet
cat >/etc/crictl.yaml <<CRI
runtime-endpoint: $CRI_SOCKET
image-endpoint: $CRI_SOCKET
timeout: 10
CRI
crictl info | jq -e 'any(.status.conditions[]; .type == "RuntimeReady" and .status == true)' >/dev/null
)

init_control_plane() (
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
kubeadm init --config "$tmp" --skip-token-print
install -d -m 0700 -o "$LAB_USER" -g "$(id -gn "$LAB_USER")" "$LAB_HOME/.kube"
install -m 0600 -o "$LAB_USER" -g "$(id -gn "$LAB_USER")" "$ADMIN" "$LAB_HOME/.kube/config"
printf '%s\n' "$LAB_USER" >"$LAB_STATE_DIR/kubeconfig.user"
sha256sum "$LAB_HOME/.kube/config" | cut -d' ' -f1 >"$LAB_STATE_DIR/kubeconfig.sha256"
if [[ $CLUSTER_MODE == single-node ]]; then
  k taint nodes "$NODE_NAME" node-role.kubernetes.io/control-plane:NoSchedule-
fi
)

join_worker() (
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
)

install_calico() (
require_root; require_api; need curl jq python3
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
base="https://raw.githubusercontent.com/projectcalico/calico/${CALICO_VERSION}/manifests"
for manifest in calico-v3-crds.yaml calico.yaml; do
  curl -fsSL --retry 3 "$base/$manifest" -o "$tmp/$manifest"
done
python3 - "$tmp/calico.yaml" "$POD_CIDR" <<'PYCODE'
from pathlib import Path
import ipaddress, re, sys
p=Path(sys.argv[1])
cidr=str(ipaddress.IPv4Network(sys.argv[2]))
s=p.read_text()
pattern=r'(?m)^( +)# - name: CALICO_IPV4POOL_CIDR\n +#   value: "[^"]+"$'
s,count=re.subn(pattern,lambda m: m[1]+'- name: CALICO_IPV4POOL_CIDR\n'+m[1]+'  value: "'+cidr+'"',s)
if count != 1:
    raise SystemExit('Calico manifest pool setting changed; review pinned release')
p.write_text(s)
PYCODE
# The pinned bundled calico.yaml declares the legacy backing IPPool CRD.
# Reject a changed pool before applying the manifest to an existing cluster.
if k get crd ippools.crd.projectcalico.org >/dev/null 2>&1; then
  existing=$(k get ippools.crd.projectcalico.org -o json)
  jq -e --arg cidr "$POD_CIDR" 'all(.items[]; .spec.cidr == $cidr)' <<<"$existing" >/dev/null ||
    die "Existing Calico IP pool differs; reset cluster rather than changing a live pool."
fi
k apply --server-side -f "$tmp/calico-v3-crds.yaml"
k apply -f "$tmp/calico.yaml"
k wait --for=condition=Established crd/ippools.crd.projectcalico.org --timeout="$WAIT_TIMEOUT"
k -n kube-system rollout status daemonset/calico-node --timeout="$WAIT_TIMEOUT"
pools=$(k get ippools.crd.projectcalico.org -o json)
jq -e --arg cidr "$POD_CIDR" '(.items | length > 0) and all(.items[]; .spec.cidr == $cidr)' <<<"$pools" >/dev/null ||
  die "Calico pool missing or does not match POD_CIDR."
if [[ $CLUSTER_MODE == single-node ]]; then
  k wait --for=condition=Ready node/"$NODE_NAME" --timeout="$WAIT_TIMEOUT"
  k -n kube-system rollout status deployment/coredns --timeout="$WAIT_TIMEOUT"
  k -n kube-system rollout status daemonset/kube-proxy --timeout="$WAIT_TIMEOUT"
  k -n kube-system rollout status deployment/calico-kube-controllers --timeout="$WAIT_TIMEOUT"
else
  echo "After adding an eligible worker, run make test to verify CoreDNS."
fi
)

# Command dispatch
main() (
ACTION=${1:-install}
CONFIRM=${2:-}
[[ $# -le 2 ]] || die "Usage: install-kubernetes.sh [install|worker|reinstall|reset|status|restart|help] [--yes]"
case "$ACTION" in
  help|--help|-h) echo "Usage: install-kubernetes.sh [install|worker|reinstall|reset|status|restart|help] [--yes]"; exit ;;
  reset|reinstall) [[ $CONFIRM == --yes ]] || die "Destructive action requires --yes." ;;
  install|worker|status|restart) [[ -z $CONFIRM ]] || die "Unexpected argument." ;;
  *) die "Unknown action: $ACTION" ;;
esac
require_root; require_os
case "$ACTION" in
  reset) exec bash "$LAB_ROOT/manage-kubernetes.sh" reset --yes ;;
  status|restart) exec bash "$LAB_ROOT/manage-kubernetes.sh" "$ACTION" ;;
  reinstall)
    require_owned
    [[ ! -f $LAB_STATE_DIR/role || $(cat "$LAB_STATE_DIR/role") == control-plane ]] || die "Use reset then worker to rejoin a worker."
    # Validate requested endpoint before resetting; CNI routes are checked after cleanup.
    check_network control-plane skip-routes
    bash "$LAB_ROOT/manage-kubernetes.sh" reset --yes ;;
esac
role=control-plane
if [[ $ACTION == worker ]]; then
  role=worker
  [[ -n $K8S_PACKAGE_VERSION ]] || die "Set K8S_PACKAGE_VERSION to the control plane package version."
  [[ -t 0 ]] || die "Join runs interactively; open a trusted terminal."
fi
if [[ $role == control-plane ]]; then
  [[ ! -e "$LAB_HOME/.kube/config" ]] || die "Existing user kubeconfig; move it aside explicitly."
  [[ $CLUSTER_MODE == single-node || $CLUSTER_MODE == multi-node ]] || die "Invalid CLUSTER_MODE."
fi
echo "[1/5] Prepare Ubuntu"
prepare_os "$role"
echo "[2/5] Configure containerd"
configure_containerd
echo "[3/5] Install Kubernetes packages"
install_packages
if [[ $role == worker ]]; then
  join_worker
  exit
fi
echo "[4/5] Initialize control plane"
init_control_plane
echo "[5/5] Install Calico and wait for readiness"
install_calico
check_anonymous_rbac
bash "$LAB_ROOT/manage-kubernetes.sh" status
)
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  main "$@"
fi
