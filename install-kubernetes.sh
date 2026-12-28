#!/usr/bin/env bash
# Install a minimal kubeadm cluster on an existing Ubuntu machine.
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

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
echo "[1/6] Prepare Ubuntu"
bash "$LAB_ROOT/install/01-prepare-os.sh" "$role"
echo "[2/6] Configure containerd"
bash "$LAB_ROOT/install/02-containerd.sh"
echo "[3/6] Install Kubernetes packages"
bash "$LAB_ROOT/install/03-kubernetes-packages.sh"
if [[ $role == worker ]]; then
  bash "$LAB_ROOT/install/join-worker.sh"
  exit
fi
echo "[4/6] Initialize control plane"
bash "$LAB_ROOT/install/04-control-plane.sh"
echo "[5/6] Install Calico and wait for readiness"
bash "$LAB_ROOT/install/05-calico.sh"
echo "[6/6] Configure kubectl Bash completion"
bash "$LAB_ROOT/install/06-cli.sh"
bash "$LAB_ROOT/manage-kubernetes.sh" status
)
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  main "$@"
fi
