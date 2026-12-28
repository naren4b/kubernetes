#!/usr/bin/env bash
# Offline checks. No cluster install, upgrade, reset or host changes.
set -Eeuo pipefail
cd "$(dirname "$0")/.."
for script in *.sh lab.conf lib/*.sh tests/*.sh install/*.sh; do bash -n "$script"; done
for stage in install.sh install/*.sh; do (source "$stage"; type stage_main >/dev/null); done
python3 -B tests/test_api_endpoint.py
bash tests/calico-webhook-tls.sh
python3 -B tests/test_metrics.py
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
LAB_USER=explicit-user SUDO_USER=other-user bash -c 'source lab.conf; [[ $LAB_USER == explicit-user ]]'
API_SERVER_HOSTNAME=8.8.8.8 bash -c 'source lab.conf; [[ $API_SERVER_HOSTNAME == 8.8.8.8.nip.io ]]'
source lib/common.sh
# Provider compatibility and safe selection.
(
  CNI=cilium CNI_REQUESTED=""
  validate_cni cilium v1.36
  validate_cni calico v1.37
  if (validate_cni cilium v1.37); then echo 'Unsupported Cilium version accepted'; exit 1; fi
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  LAB_STATE_DIR=$tmp
  k() { echo '{"items":[{"metadata":{"name":"calico-node"}}]}'; }
  [[ $(resolve_cni) == calico ]]
  if (CNI_REQUESTED=cilium; resolve_cni); then echo 'Live CNI switch accepted'; exit 1; fi
  k() { echo '{"items":[] }'; }
  [[ $(resolve_cni) == cilium ]]
  echo calico > "$tmp/cni"
  [[ $(resolve_cni) == calico ]]
  k() { echo '{"items":[{"metadata":{"name":"calico-node"}},{"metadata":{"name":"cilium"}}]}'; }
  if (detect_cni); then echo 'Mixed CNI accepted'; exit 1; fi
)
# Exact patch defaults for supported release lines.
for pair in v1.35:1.35.12-1.1 v1.36:1.36.8-1.1 v1.37:1.37.4-1.1; do
  env -u K8S_PACKAGE_VERSION K8S_MINOR="${pair%%:*}" EXPECTED="${pair#*:}" bash -c 'source lab.conf; [[ $DEFAULT_K8S_PACKAGE_VERSION == "$EXPECTED" && -z $K8S_PACKAGE_VERSION ]]'
done
K8S_MINOR=v1.36 K8S_PACKAGE_VERSION=1.36.7-1.1 bash -c 'source lab.conf; [[ $K8S_PACKAGE_VERSION == 1.36.7-1.1 ]]'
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
validate_os ubuntu 22.04
validate_os ubuntu 26.10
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
(
  k() {
    [[ $* == '--request-timeout=10s create -f - -o json' ]] || return 1
    jq -e '
      .kind == "SubjectAccessReview" and
      .spec.user == "system:anonymous" and
      .spec.groups == ["system:unauthenticated"] and
      (.spec.resourceAttributes |
        if .resource == "clusterrolebindings" then
          .verb == "create" and .group == "rbac.authorization.k8s.io"
        else
          .verb == "list" and .group == "" and
          (.resource == "secrets" or .resource == "pods" or .resource == "nodes")
        end)
    ' >/dev/null || return 1
    echo '{"status":{"allowed":false}}'
  }
  check_anonymous_rbac
)
if (k() { cat >/dev/null; echo '{"status":{"allowed":true}}'; }; check_anonymous_rbac); then echo 'Anonymous allow accepted'; exit 1; fi
if (k() { cat >/dev/null; return 1; }; check_anonymous_rbac); then echo 'Missing API result accepted'; exit 1; fi
if (k() { cat >/dev/null; echo '{"status":{}}'; }; check_anonymous_rbac); then echo 'Missing allowed field accepted'; exit 1; fi
if (k() { cat >/dev/null; echo '{"status":{"allowed":false,"evaluationError":"review failed"}}'; }; check_anonymous_rbac); then echo 'Failed evaluation accepted'; exit 1; fi
[[ $(upgrade_target v1.36.8 1.36.9-1.1) == v1.36.9 ]]
[[ $(upgrade_target v1.36.8 1.37.0-1.1) == v1.37.0 ]]
for version in 1.36.8-1.1 1.36.7-1.1 1.35.9-1.1 1.38.0-1.1 1.37.0 1.37.0-rc.1 latest; do
  if upgrade_target v1.36.8 "$version"; then echo "Invalid upgrade accepted: $version"; exit 1; fi
done
for target in install cluster worker join-token status test security troubleshoot restart prereq prepare runtime packages control-plane cni cli logs; do make -n "$target" >/dev/null; done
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
  K8S_MINOR=v1.36 CNI=cilium
  require_root() { :; }
  require_os() { :; }
  bash() {
    case "$1" in
      "$LAB_ROOT/install/01-prepare-os.sh") [[ $2 == control-plane ]] && echo prepare >> "$tmp/steps" ;;
      "$LAB_ROOT/install/02-containerd.sh") echo runtime >> "$tmp/steps" ;;
      "$LAB_ROOT/install/03-kubernetes-packages.sh") echo packages >> "$tmp/steps" ;;
      "$LAB_ROOT/install/04-control-plane.sh") echo control-plane >> "$tmp/steps" ;;
      "$LAB_ROOT/install/05-cni.sh") echo cni >> "$tmp/steps" ;;
      "$LAB_ROOT/install/06-cli.sh") echo cli >> "$tmp/steps" ;;
      "$LAB_ROOT/install/07-metrics-server.sh") echo metrics >> "$tmp/steps" ;;
      "$LAB_ROOT/manage-kubernetes.sh") [[ $2 == status ]] && echo status >> "$tmp/steps" ;;
      *) return 1 ;;
    esac
  }
  main
  [[ $(cat "$tmp/steps") == "$(printf 'prepare\nruntime\npackages\ncontrol-plane\ncni\ncli\nmetrics\nstatus')" ]]

)
# Verify the webhook is part of readiness and a failed rollout is not ignored.
(
  detect_cni() { echo calico; }
  k() { printf '%s\n' "$*" >> "$tmp/calls"; }
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  wait_core_networking
  grep -Fq 'rollout status deployment/calico-webhooks' "$tmp/calls"
  k() { [[ $* != *'rollout status deployment/calico-webhooks'* ]]; }
  if wait_core_networking; then echo 'Unready webhook accepted'; exit 1; fi
  detect_cni() { echo cilium; }
  k() { printf '%s\n' "$*" >> "$tmp/cilium"; }
  wait_core_networking
  grep -Fq 'rollout status daemonset/cilium' "$tmp/cilium"
  grep -Fq 'rollout status deployment/cilium-operator' "$tmp/cilium"
  ! grep -q calico "$tmp/cilium"
)
# Configure a temporary Bash home twice, without changing the real account.
(
  source install/06-cli.sh
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  LAB_HOME=$tmp
  printf '%s\n' '# existing settings' > "$tmp/.bashrc"
  runuser() { shift 3; "$@"; }
  configure_bash_completion
  configure_bash_completion
  [[ $(grep -c '^# BEGIN Kubernetes lab CLI$' "$tmp/.bashrc") == 1 ]]
  grep -Fxq '# existing settings' "$tmp/.bashrc"
  grep -Fxq '  alias k=kubectl' "$tmp/.bashrc"
  grep -Fxq '  complete -o default -F __start_kubectl k' "$tmp/.bashrc"
  bash -n "$tmp/.bashrc"
)
# Confirm DNS and direct-IP server certificate SANs.
(
  source install/04-control-plane.sh
  [[ $(api_server_sans 8.8.8.8.nip.io) == "$(printf '  - "%s"\n' 8.8.8.8.nip.io 8.8.8.8)" ]]
  [[ $(api_server_sans api.example.com) == '  - "api.example.com"' ]]
)
# Mock the bootstrap on a fresh home: no network, APT or cluster changes.
(
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  export LAB_DIR="$tmp/kubernetes" LAB_USER="$(id -un)"
  source() {
    if [[ $1 == /etc/os-release ]]; then ID=ubuntu; VERSION_ID=26.04; else builtin source "$@"; fi
  }
  git() {
    case "$1" in
      clone) [[ $* == *'--branch v1.36 https://github.com/naren4b/kubernetes.git'* ]]; mkdir "$LAB_DIR"; touch "$LAB_DIR/install.sh" "$LAB_DIR/Makefile" ;;
      rev-parse) echo mock-revision ;;
      *) return 1 ;;
    esac
  }
  # The script uses sudo env as a non-root user and env directly as root.
  env() { printf '%s\n' "$*" >> "$tmp/bootstrap-calls"; }
  sudo() { "$@"; }
  builtin source "$LAB_ROOT/bootstrap.sh" v1.36 https://api.example.com:6443
  grep -Eq 'K8S_MINOR=v1.36 API_SERVER_HOSTNAME=api.example.com CNI=cilium .*bash install.sh' "$tmp/bootstrap-calls"
  grep -Eq 'K8S_MINOR=v1.36 API_SERVER_HOSTNAME=api.example.com CNI=cilium .*make install' "$tmp/bootstrap-calls"
  if main; then echo 'Existing bootstrap directory accepted'; exit 1; fi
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
