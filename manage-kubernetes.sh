#!/usr/bin/env bash
# Local lifecycle, health, security and troubleshooting commands.
source "$(dirname "$0")/lib/common.sh"

status() (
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
)

smoke_test() (
require_root; require_api
k wait --for=condition=Ready nodes --all --timeout="$WAIT_TIMEOUT"
wait_core_networking
ns="lab-smoke-$(date +%s)-$$"
k create namespace "$ns"
trap 'k delete namespace "$ns" --ignore-not-found --wait=false' EXIT
k -n "$ns" create deployment web --image="$TEST_WEB_IMAGE"
k -n "$ns" expose deployment web --port=80
k -n "$ns" run client --image="$TEST_CLIENT_IMAGE" --restart=Never --command -- sleep 600
k -n "$ns" rollout status deployment/web --timeout="$WAIT_TIMEOUT"
k -n "$ns" wait --for=condition=Ready pod/client --timeout="$WAIT_TIMEOUT"
k -n "$ns" exec client -- nslookup kubernetes.default.svc.cluster.local
k -n "$ns" exec client -- nslookup "web.$ns.svc.cluster.local"
k -n "$ns" exec client -- wget -qO- -T 10 "http://web.$ns.svc.cluster.local"
echo "DNS and HTTP Service checks passed."
)

security() (
require_root; require_api; need kubeadm stat ss
echo '=== Anonymous API permissions (representative RBAC checks) ==='
check_anonymous_rbac
echo '=== Certificate expiry ==='
kubeadm certs check-expiration
echo '=== Credential file permissions (metadata only) ==='
stat -c '%a %U:%G %n' "$ADMIN" /etc/kubernetes/pki/ca.key /etc/kubernetes/pki/etcd/ca.key
echo '=== Listening TCP sockets ==='
ss -ltn
echo '=== Namespace Pod Security labels ==='
k get namespaces -L pod-security.kubernetes.io/enforce,pod-security.kubernetes.io/audit,pod-security.kubernetes.io/warn
echo '=== Network policies ==='
k get networkpolicies -A
echo '=== Cluster role binding names ==='
k get clusterrolebindings -o custom-columns=NAME:.metadata.name,ROLE:.roleRef.name
echo 'Review results against OPERATIONS.md. This is not a compliance scan.'
)

troubleshoot() (
require_root
run() { printf '\n=== %s ===\n' "$*"; "$@" || echo "Check failed: $*"; }
echo 'Local diagnostics may contain sensitive host details. Redact before sharing.'
run systemctl --no-pager status containerd kubelet
run crictl ps -a
run ip -br addr
run ip route
run ss -ltn
run df -h
run free -m
if [[ -f $ADMIN ]]; then
  run k --request-timeout=10s get --raw='/readyz?verbose'
  run k --request-timeout=10s get nodes -o wide
  run k --request-timeout=10s get pods -A -o wide
  run k --request-timeout=10s get events -A --sort-by=.lastTimestamp
fi
echo 'For deeper local investigation: sudo journalctl -u kubelet -u containerd -n 100 --no-pager'
echo 'See OPERATIONS.md.'
)

restart() (
require_root; require_owned
systemctl restart containerd kubelet
if [[ -f $ADMIN ]]; then
  k wait --for=condition=Ready "node/$NODE_NAME" --timeout="$WAIT_TIMEOUT"
fi
status
)

reset_cluster() (
require_root; require_os; require_owned
[[ ${1:-} == --yes ]] || die "Reset destroys local cluster state; use --yes."
# Do not leave Cilium BPF state behind or switch provider on a reused host.
if [[ -f $LAB_STATE_DIR/cni && $(cat "$LAB_STATE_DIR/cni") == cilium ]] ||
   compgen -G '/etc/cni/net.d/*cilium*' >/dev/null; then
  die "Cilium reset is not automated. Restore the clean VM snapshot or use a fresh VM."
fi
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
reset_api_endpoint
rm -f "$LAB_STATE_DIR/cni" "$LAB_STATE_DIR/owned" "$LAB_STATE_DIR/role" "$LAB_STATE_DIR/kubeconfig.sha256" "$LAB_STATE_DIR/kubeconfig.user"
echo "Local cluster reset. Packages, images, host settings and possible local volume data retained."
echo "Firewall rules may remain. No host-wide firewall flush. Reset other nodes separately."
echo "For the original Ubuntu state, restore the clean pre-install VM snapshot through your infrastructure tools."
)

join_token() (
require_root; require_api
[[ -t 1 ]] || die "Print join credentials only to a private terminal."
echo "Control-plane Kubernetes package: $(dpkg-query -W -f='${Version}' kubeadm)"
echo "Copy the token and CA hash privately to the worker; do not commit or publish them."
kubeadm token create --ttl "$JOIN_TOKEN_TTL" --print-join-command
)

action=${1:-help}
[[ $# -le 2 ]] || die "Too many arguments."
case "$action" in
  help|--help|-h)
    echo "Usage: manage-kubernetes.sh [status|test|security|troubleshoot|restart|join-token|reset|reinstall] [--yes]" ;;
  reset|reinstall)
    [[ ${2:-} == --yes ]] || die "Destructive action requires --yes."
    if [[ $action == reset ]]; then
      reset_cluster --yes
    else
      exec bash "$LAB_ROOT/install-kubernetes.sh" reinstall --yes
    fi ;;
  status|test|security|troubleshoot|restart|join-token)
    [[ $# == 1 ]] || die "Unexpected argument."
    case "$action" in
      test) smoke_test ;;
      join-token) join_token ;;
      *) "$action" ;;
    esac ;;
  *) die "Unknown action: $action" ;;
esac
