#!/usr/bin/env bash
# Offline checks. No cluster install, upgrade, reset or host changes.
set -Eeuo pipefail
cd "$(dirname "$0")/.."
for script in *.sh lab.conf lib/*.sh tests/*.sh install/*.sh; do bash -n "$script"; done
for stage in install.sh install/*.sh; do (source "$stage"; type stage_main >/dev/null); done
bash install-kubernetes.sh help
bash manage-kubernetes.sh help
for action in reset reinstall unsupported; do
  if bash install-kubernetes.sh "$action"; then echo "Invalid action accepted: $action"; exit 1; fi
  if bash manage-kubernetes.sh "$action"; then echo "Invalid action accepted: $action"; exit 1; fi
done
if bash upgrade-kubernetes.sh 1.36.9-1.1; then echo 'Upgrade accepted without confirmation'; exit 1; fi
if make upgrade CONFIRM=no UPGRADE_PACKAGE_VERSION=1.36.9-1.1 >/dev/null 2>&1; then echo 'Make upgrade accepted without confirmation'; exit 1; fi
if make upgrade CONFIRM=yes UPGRADE_PACKAGE_VERSION= >/dev/null 2>&1; then echo 'Make upgrade accepted without version'; exit 1; fi
if make reset CONFIRM=no >/dev/null 2>&1; then echo 'Make reset accepted without confirmation'; exit 1; fi
if make destroy CONFIRM=no >/dev/null 2>&1; then echo 'Make destroy accepted without confirmation'; exit 1; fi
if make reinstall CONFIRM=no >/dev/null 2>&1; then echo 'Make reinstall accepted without confirmation'; exit 1; fi
NODE_IP=192.0.2.5 HTTP_HOST_PORT=8080 bash -c 'source lab.conf; [[ $NODE_IP == 192.0.2.5 && $HTTP_HOST_PORT == 8080 && $CLUSTER_MODE == single-node ]]'
env -u SSH_PORT -u API_SERVER_PORT -u HTTP_HOST_PORT -u HTTPS_HOST_PORT bash -c 'source lab.conf; [[ $SSH_PORT == 22 && $API_SERVER_PORT == 6443 && $HTTP_HOST_PORT == 80 && $HTTPS_HOST_PORT == 443 ]]'
source lib/common.sh
# Check exact official repository paths, including the slash after stable:.
[[ "$(kubernetes_repo_url v1.36)/Release.key" == 'https://pkgs.k8s.io/core:/stable:/v1.36/deb/Release.key' ]]
[[ "$(kubernetes_repo_url v1.37)/" == 'https://pkgs.k8s.io/core:/stable:/v1.37/deb/' ]]
if (kubernetes_repo_url latest); then echo 'Invalid repository minor accepted'; exit 1; fi
# Mock the package checks and APT commands; never install packages in tests.
(
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  PREREQUISITE_PACKAGES=(make curl)
  need() { :; }
  apt-get() { printf '%s\n' "$*" >> "$tmp/apt"; }
  dpkg-query() { printf 'install ok installed'; }
  install_prerequisite_tools
  [[ ! -e $tmp/apt ]]
  dpkg-query() { [[ $3 != make ]] && printf 'install ok installed'; }
  install_prerequisite_tools
  [[ $(cat "$tmp/apt") == "$(printf 'update\ninstall -y make')" ]]
)
validate_os ubuntu 24.04
validate_os ubuntu 26.04
if (validate_os ubuntu 22.04); then echo 'Unreviewed Ubuntu 22.04 accepted'; exit 1; fi
if (validate_os ubuntu 26.10); then echo 'Unreviewed Ubuntu 26.10 accepted'; exit 1; fi
if (validate_os debian 26.04); then echo 'Unsupported distribution accepted'; exit 1; fi
report_host_resources control-plane 2 4096 100
report_host_resources control-plane 24 12288 1000
report_host_resources worker 1 1024 5
if (report_host_resources control-plane 1 4096 100); then echo 'Unsupported control-plane CPU count accepted'; exit 1; fi
# A host-managed firewall is a warning, not a reason to bypass kubeadm checks.
(
  require_root() { :; }
  require_os() { :; }
  need() { :; }
  fresh_node() { :; }
  report_host_resources() { :; }
  ufw() { [[ $1 == status ]] && echo 'Status: active'; }
  check_network() { [[ $1 == control-plane ]]; }
  preflight control-plane
)
# Simulate allowed, denied and unavailable authorization checks; no real API calls.
(k() { echo no; return 1; }; check_anonymous_rbac)
if (k() { echo yes; }; check_anonymous_rbac); then echo 'Anonymous allow accepted'; exit 1; fi
if (k() { return 1; }; check_anonymous_rbac); then echo 'Missing API result accepted'; exit 1; fi
[[ $(upgrade_target v1.36.8 1.36.9-1.1) == v1.36.9 ]]
[[ $(upgrade_target v1.36.8 1.37.0-1.1) == v1.37.0 ]]
for version in 1.36.8-1.1 1.36.7-1.1 1.35.9-1.1 1.38.0-1.1 1.37.0 1.37.0-rc.1 latest; do
  if upgrade_target v1.36.8 "$version"; then echo "Invalid upgrade accepted: $version"; exit 1; fi
done
for target in install cluster worker join-token status test security troubleshoot restart prereq prepare runtime packages control-plane cni logs; do make -n "$target" >/dev/null; done
make -n upgrade CONFIRM=yes UPGRADE_PACKAGE_VERSION=1.36.9-1.1 >/dev/null
make -n reset CONFIRM=yes >/dev/null
make -n destroy CONFIRM=yes >/dev/null
make -n reinstall CONFIRM=yes >/dev/null
# Mock installation steps to verify dispatch without root, APT or kubeadm.
(
  source ./install-kubernetes.sh
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  LAB_HOME=$tmp
  CLUSTER_MODE=single-node
  require_root() { :; }
  require_os() { :; }
  bash() {
    case "$1" in
      "$LAB_ROOT/install/01-prepare-os.sh") [[ $2 == control-plane ]] && echo prepare >> "$tmp/steps" ;;
      "$LAB_ROOT/install/02-containerd.sh") echo runtime >> "$tmp/steps" ;;
      "$LAB_ROOT/install/03-kubernetes-packages.sh") echo packages >> "$tmp/steps" ;;
      "$LAB_ROOT/install/04-control-plane.sh") echo control-plane >> "$tmp/steps" ;;
      "$LAB_ROOT/install/05-calico.sh") echo calico >> "$tmp/steps" ;;
      "$LAB_ROOT/manage-kubernetes.sh") [[ $2 == status ]] && echo status >> "$tmp/steps" ;;
      *) return 1 ;;
    esac
  }
  main
  [[ $(cat "$tmp/steps") == "$(printf 'prepare\nruntime\npackages\ncontrol-plane\ncalico\nstatus')" ]]

)
# Verify real log tee/exit behavior with an isolated fixture, not a VM stage.
(
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  INSTALL_LOG_DIR="$tmp/logs"
  require_root() { :; }
  require_os() { :; }
  printf '%s\n' 'stage_main() { echo fixture-success; }' > "$tmp/success.sh"
  printf '%s\n' 'stage_main() { echo fixture-error >&2; false; echo must-not-run; }' > "$tmp/failure.sh"
  run_logged_stage sample-ok "$tmp/success.sh"
  if run_logged_stage sample-error "$tmp/failure.sh"; then echo 'Failed stage reported success'; exit 1; fi
  grep -q 'fixture-success' "$tmp"/logs/sample-ok-*.log
  grep -q 'fixture-error' "$tmp"/logs/sample-error-*.log
  grep -q 'Stage failed (exit 1)' "$tmp"/logs/sample-error-*.log
  if grep -q must-not-run "$tmp"/logs/sample-error-*.log; then echo 'Stage did not stop on error'; exit 1; fi
  [[ $(stat -c %a "$tmp/logs") == 700 ]]
  for log in "$tmp"/logs/*.log; do [[ $(stat -c %a "$log") == 600 ]]; done
)
# A denied download must not call GPG or overwrite a previously trusted key.
(
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  printf 'existing-key' > "$tmp/key.gpg"
  curl() { return 22; }
  gpg() { touch "$tmp/gpg-called"; return 1; }
  if download_repository_key https://pkgs.k8s.io/example "$tmp/key.gpg"; then echo 'HTTP error accepted'; exit 1; fi
  [[ ! -e "$tmp/gpg-called" && $(cat "$tmp/key.gpg") == existing-key ]]
)
[[ ! -d addons && ! -d labs && ! -d bootstrap && ! -d operations ]]
echo 'Offline lifecycle checks passed.'
