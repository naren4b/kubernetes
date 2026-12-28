#!/usr/bin/env bash
# Prerequisites: dedicated Ubuntu; defaults and overrides in lab.conf.
source "$(dirname "$0")/../lib/common.sh"
ACTION=${1:-install}
CONFIRM=${2:-}
[[ $# -le 2 ]] || die "Usage: cluster.sh [install|worker|reinstall|reset|status|restart|storage|help] [--yes]"
case "$ACTION" in
  help|--help|-h) echo "Usage: cluster.sh [install|worker|reinstall|reset|status|restart|storage|help] [--yes]"; exit ;;
  reset|reinstall) [[ $CONFIRM == --yes ]] || die "Destructive action requires --yes." ;;
  install|worker|status|restart|storage) [[ -z $CONFIRM ]] || die "Unexpected argument." ;;
  *) die "Unknown action: $ACTION" ;;
esac
require_root; require_os
case "$ACTION" in
  reset) exec bash "$LAB_ROOT/operations/reset.sh" --yes ;;
  status|restart) exec bash "$LAB_ROOT/operations/$ACTION.sh" ;;
  storage) exec bash "$LAB_ROOT/addons/storage.sh" ;;
  reinstall)
    require_owned
    [[ ! -f $LAB_STATE_DIR/role || $(cat "$LAB_STATE_DIR/role") == control-plane ]] || die "Use reset then worker to rejoin a worker."
    # Validate requested endpoint before resetting; CNI routes are checked after cleanup.
    check_network control-plane skip-routes
    bash "$LAB_ROOT/operations/reset.sh" --yes ;;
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
bash "$LAB_ROOT/bootstrap/00-prepare-os.sh" "$role"
bash "$LAB_ROOT/bootstrap/01-containerd.sh"
bash "$LAB_ROOT/bootstrap/02-kubernetes.sh"
if [[ $role == worker ]]; then
  exec bash "$LAB_ROOT/bootstrap/04-worker.sh"
fi
bash "$LAB_ROOT/bootstrap/03-control-plane.sh"
bash "$LAB_ROOT/bootstrap/05-cni.sh"
bash "$LAB_ROOT/operations/status.sh"
