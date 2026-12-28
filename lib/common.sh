#!/usr/bin/env bash
# Shared prerequisites, settings and safety checks; source from a lab script.
set -Eeuo pipefail
trap 'printf "Lab command failed at %s:%s\n" "${BASH_SOURCE[0]}" "$LINENO" >&2' ERR
LAB_ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$LAB_ROOT/lab.conf"
export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=l
LAB_HOME=$(getent passwd "$LAB_USER" | cut -d: -f6)
die() { echo "$*" >&2; exit 1; }
require_root() { [[ $EUID == 0 ]] || die "Run with sudo."; }
validate_os() {
  local detected_id=$1 detected_version=$2
  [[ $detected_id == "$OS_ID" ]] || die "Unsupported distribution: $detected_id $detected_version. Use Ubuntu with APT and systemd."
  printf 'Detected OS: %s %s\n' "$detected_id" "$detected_version"
}
require_os() (
  source /etc/os-release
  validate_os "${ID:-unknown}" "${VERSION_ID:-unknown}"
  need apt-get systemctl
)
need() { local cmd; for cmd in "$@"; do command -v "$cmd" >/dev/null || die "Missing prerequisite: $cmd"; done; }
require_owned() { [[ -f $LAB_STATE_DIR/owned ]] || die "No lab ownership marker; unmanaged cluster refused."; }
require_control_plane() { require_owned; [[ -f $ADMIN ]] || die "Run on the lab control plane."; }
k() { kubectl --kubeconfig="$ADMIN" "$@"; }
require_api() {
  require_control_plane
  k --request-timeout=10s get --raw=/readyz >/dev/null
}
fresh_node() {
  [[ ! -e $ADMIN && ! -e /etc/kubernetes/kubelet.conf && ! -e /etc/kubernetes/manifests/kube-apiserver.yaml && ! -d /var/lib/etcd/member ]] ||
    die "Existing or partial cluster detected; reset only an owned lab before retrying."
}
mark_owned() {
  install -d -m 0700 "$LAB_STATE_DIR"
  touch "$LAB_STATE_DIR/owned"
  printf '%s\n' "$1" >"$LAB_STATE_DIR/role"
}
detect_ip() {
  NODE_IP=${NODE_IP:-$(ip -4 route get 1.1.1.1 | awk '{for(i=1;i<=NF;i++) if($i=="src" && !found) {print $(i+1); found=1}}')}
  [[ -n $NODE_IP ]] || die "Set NODE_IP explicitly."
}
check_network() {
  detect_ip
  python3 - "$NODE_IP" "$API_SERVER_HOSTNAME" "$POD_CIDR" "$SERVICE_CIDR" "$API_SERVER_PORT" "$NODE_NAME" "$1" "${2:-check-routes}" <<'PY'
import ipaddress, json, re, subprocess, sys
ip, host, pod, svc, port, name, role, route_check = sys.argv[1:]
ipaddress.IPv4Address(ip)
if not re.fullmatch(r'(?=.{1,253}$)[a-z0-9](?:[a-z0-9-]*[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]*[a-z0-9])?)*', name):
    raise SystemExit("NODE_NAME must be a lowercase DNS name")
if not re.fullmatch(r'(?=.{1,253}$)[a-zA-Z0-9](?:[a-zA-Z0-9-]*[a-zA-Z0-9])?(?:\.[a-zA-Z0-9](?:[a-zA-Z0-9-]*[a-zA-Z0-9])?)*', host):
    raise SystemExit("Set a valid API_SERVER_HOSTNAME")
try:
    ipaddress.ip_address(host)
except ValueError:
    pass
else:
    raise SystemExit("API_SERVER_HOSTNAME must be a hostname")
if not port.isdecimal() or not 1 <= int(port) <= 65535:
    raise SystemExit("Invalid API server port")
local = {a['local'] for i in json.loads(subprocess.check_output(['ip','-j','-4','addr'])) for a in i.get('addr_info', [])}
if ip not in local:
    raise SystemExit("NODE_IP must be a local IPv4 address")
nets = [ipaddress.IPv4Network(x) for x in (pod,svc)]
if nets[0].overlaps(nets[1]):
    raise SystemExit("Pod and Service CIDRs overlap")
for route in ([] if route_check == 'skip-routes' else json.loads(subprocess.check_output(['ip','-j','-4','route','show','table','all']))):
    dst = route.get('dst','default')
    if dst != 'default' and any(n.overlaps(ipaddress.IPv4Network(dst,strict=False)) for n in nets):
        raise SystemExit(f"Cluster CIDR overlaps host route {dst}")
PY
  python3 "$LAB_ROOT/lib/api_endpoint.py" check "$NODE_IP" "$API_SERVER_HOSTNAME" "$API_SERVER_PORT" "$1"
}

configure_api_endpoint() {
  python3 "$LAB_ROOT/lib/api_endpoint.py" configure "$NODE_IP" "$API_SERVER_HOSTNAME" "$API_SERVER_PORT" /etc/hosts "$LAB_STATE_DIR/api-hosts-entry"
}

reset_api_endpoint() {
  python3 "$LAB_ROOT/lib/api_endpoint.py" reset /etc/hosts "$LAB_STATE_DIR/api-hosts-entry"
}

# Report actual capacity without imposing custom sizing limits.
report_host_resources() {
  local role=$1 cpus=$2 ram_mib=$3 disk_gib=$4
  printf 'Host capacity: %s CPUs, %s MiB RAM, %s GiB free root disk.\n' "$cpus" "$ram_mib" "$disk_gib"
  if [[ $role == control-plane && $cpus -lt 2 ]]; then
    die "Kubeadm requires at least 2 CPUs on a control-plane machine."
  fi
  if (( ram_mib < WARN_RAM_MIB )); then
    echo "Warning: kubeadm recommends at least 2 GB provisioned RAM per node. Review available memory." >&2
  fi
  if (( disk_gib < WARN_FREE_DISK_GIB )); then
    echo "Warning: limited root disk space; allow enough space for images, logs and etcd." >&2
  fi
  echo "Kubernetes uses the available node capacity; kubeadm preflight checks remain enabled."
}
preflight() {
  require_root; require_os; need python3 ip systemctl
  fresh_node
  report_host_resources "$1" "$(nproc)" "$(awk '/^MemTotal:/ {print int($2/1024)}' /proc/meminfo)" "$(df -Pk / | awk 'NR==2 {print int($4/1048576)}')"
  if command -v ufw >/dev/null && ufw status | grep -q '^Status: active'; then
    echo "Warning: active UFW may interfere with Kubernetes and CNI traffic. Network rules are managed externally." >&2
  fi
  check_network "$1"
}

# Wait for known core workloads, not arbitrary experiment Pods.
# Keep provider selection separate from the installed cluster's actual CNI.
validate_cni() {
  case "$1" in
    calico) ;;
    cilium) [[ $2 == v1.35 || $2 == v1.36 ]] ||
      die "Pinned Cilium $CILIUM_VERSION is validated for Kubernetes v1.35/v1.36; select CNI=calico for $2." ;;
    *) die "Choose CNI=cilium or CNI=calico." ;;
  esac
}
detect_cni() {
  local workloads provider
  workloads=$(k -n kube-system get daemonsets -o json) || die "Cannot inspect installed CNI."
  provider=$(jq -er '[.items[].metadata.name | select(. == "calico-node" or . == "cilium")] |
    if length > 1 then error("Both CNIs detected; refusing mixed installation")
    elif length == 0 then "none" elif .[0] == "calico-node" then "calico" else "cilium" end' <<<"$workloads") ||
    die "Cannot determine installed CNI."
  printf '%s\n' "$provider"
}
resolve_cni() {
  local found recorded=""
  found=$(detect_cni) || return 1
  if [[ -f $LAB_STATE_DIR/cni ]]; then
    recorded=$(cat "$LAB_STATE_DIR/cni")
    [[ $recorded == calico || $recorded == cilium ]] || die "Invalid lab CNI marker."
    [[ $found == none || $found == "$recorded" ]] || die "Installed CNI differs from lab marker."
  fi
  if [[ -n $recorded ]]; then found=$recorded; fi
  if [[ $found == none ]]; then found=$CNI; fi
  [[ -z $CNI_REQUESTED || $CNI_REQUESTED == "$found" ]] ||
    die "Cannot change an existing cluster CNI; use a fresh VM."
  printf '%s\n' "$found"
}
require_cni_provider() {
  local provider version
  provider=$(resolve_cni) || return 1
  [[ $provider == "$1" ]] || die "Selected CNI is $provider, not $1. Use a fresh VM to switch."
  version=$(k version -o json | jq -er '.serverVersion.gitVersion') || die "Cannot inspect Kubernetes version."
  validate_cni "$provider" "${version%.*}"
  printf '%s\n' "$provider" >"$LAB_STATE_DIR/cni"
}

wait_core_networking() {
  local workload provider
  local -a workloads
  provider=$(detect_cni) || return 1
  case "$provider" in
    calico) workloads=(daemonset/calico-node deployment/calico-kube-controllers deployment/calico-webhooks) ;;
    cilium) workloads=(daemonset/cilium deployment/cilium-operator) ;;
    *) die "No supported CNI found." ;;
  esac
  workloads+=(deployment/coredns daemonset/kube-proxy)
  for workload in "${workloads[@]}"; do
    if ! k -n kube-system rollout status "$workload" --timeout="$WAIT_TIMEOUT"; then
      echo "Core workload not ready: $workload" >&2
      k -n kube-system get pods -o wide || true
      k -n kube-system get events --sort-by=.lastTimestamp || true
      return 1
    fi
  done
}

# Check representative sensitive API actions without reading any resources.
check_anonymous_rbac() {
  local result action verb resource group
  # Ask as an administrator, not as the anonymous identity. An anonymous
  # user may be denied permission to create a SelfSubjectAccessReview.
  for action in 'list secrets' 'list pods' 'list nodes' 'create clusterrolebindings rbac.authorization.k8s.io'; do
    read -r verb resource group <<<"$action"
    if ! result=$(jq -n --arg verb "$verb" --arg resource "$resource" --arg group "$group" '
      {apiVersion:"authorization.k8s.io/v1",kind:"SubjectAccessReview",
       spec:{user:"system:anonymous",groups:["system:unauthenticated"],
       resourceAttributes:{verb:$verb,resource:$resource,group:$group}}}
    ' | k --request-timeout=10s create -f - -o json); then
      die "Could not verify anonymous API permission: $verb $resource"
    fi
    if jq -e '.status.allowed == true' <<<"$result" >/dev/null; then
      die "Unexpected anonymous API permission: $verb $resource"
    fi
    jq -e '(.status.allowed == false) and ((.status.evaluationError // "") == "")' \
      <<<"$result" >/dev/null || die "Could not verify anonymous API permission: $verb $resource"
  done
  echo "Anonymous RBAC checks passed for secrets, Pods, nodes and ClusterRoleBindings."
}

# Each installation stage runs in a new shell, so pipefail and errexit remain
# effective even while tee writes the private stage log.
run_logged_stage() (
  local name=$1 script=$2 log
  shift 2
  require_root; require_os
  install -d -m 0700 "$INSTALL_LOG_DIR"
  log=$(mktemp "$INSTALL_LOG_DIR/$name-$(date -u +%Y%m%dT%H%M%SZ)-XXXXXX.log")
  chmod 0600 "$log"
  printf 'Stage: %s | Log: %s\n' "$name" "$log" | tee -a "$log"
  set +e
  bash -Eeuo pipefail -c 'source "$1"; shift; stage_main "$@"' bash "$script" "$@" 2>&1 | tee -a "$log"
  local -a codes=("${PIPESTATUS[@]}")
  set -e
  if (( codes[1] != 0 )); then
    die "Could not write stage log: $log"
  fi
  if (( codes[0] != 0 )); then
    printf 'Stage failed (exit %s): %s\n' "${codes[0]}" "$name" | tee -a "$log"
    exit "${codes[0]}"
  fi
  printf 'Stage complete: %s\n' "$name" | tee -a "$log"
)

# Download before replacing the keyring. Never send an HTTP error body to GPG.
download_repository_key() (
  local url=$1 destination=$2 temp
  temp=$(mktemp -d "$(dirname "$destination")/.kubernetes-key.XXXXXX")
  trap 'rm -rf "$temp"' EXIT
  if ! curl -fsSL --retry 3 --connect-timeout 15 --max-time 90 \
      --proto '=https' --proto-redir '=https' \
      -w 'Signing key HTTP %{http_code} %{url_effective}\n' \
      "$url" -o "$temp/Release.key"; then
    die "Kubernetes signing key download failed. Check repository/CDN connectivity; existing keyring unchanged."
  fi
  if ! gpg --batch --yes --dearmor -o "$temp/keyring.gpg" "$temp/Release.key"; then
    die "Kubernetes signing key is invalid; existing keyring unchanged."
  fi
  [[ -s $temp/keyring.gpg ]] || die "Empty Kubernetes signing key."
  chmod 0644 "$temp/keyring.gpg"
  mv -f -- "$temp/keyring.gpg" "$destination"
)

# Same official URL for the signing key and APT source; avoid divergent paths.
kubernetes_repo_url() {
  local minor=$1
  [[ $minor =~ ^v1\.[0-9]+$ ]] || die "Invalid Kubernetes minor."
  printf 'https://pkgs.k8s.io/core:/stable:/%s/deb' "$minor"
}
configure_kubernetes_repo() {
  local repo
  repo=$(kubernetes_repo_url "$1")
  install -d -m 0755 /etc/apt/keyrings
  download_repository_key "$repo/Release.key" /etc/apt/keyrings/kubernetes-apt-keyring.gpg
  printf 'deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] %s/ /\n' "$repo" >/etc/apt/sources.list.d/kubernetes.list
  apt-get update
}

# Can run before Make or Python is present. Never starts Kubernetes.
install_prerequisite_tools() {
  local package
  local -a missing=()
  need apt-get dpkg-query
  for package in "${PREREQUISITE_PACKAGES[@]}"; do
    if ! dpkg-query -W -f='${Status}' "$package" 2>/dev/null | grep -qx 'install ok installed'; then
      missing+=("$package")
    fi
  done
  if (( ${#missing[@]} )); then
    apt-get update
    apt-get install -y "${missing[@]}"
  else
    echo "Prerequisite packages already installed."
  fi
  need make python3 curl gpg ip jq free modprobe
  if ! python3 -c 'import tomllib' 2>/dev/null; then
    apt-get install -y python3-tomli
    python3 -c 'import tomli' || die "Python TOML parser is required."
  fi
}

upgrade_target() {
  python3 - "$1" "$2" <<'PY'
import re
import sys

current, package = sys.argv[1:]
old = re.fullmatch(r"v(1)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)", current)
new = re.fullmatch(r"(1)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)-[0-9]+(?:\.[0-9]+)*", package)
if not old or not new:
    sys.exit("Use stable versions and an exact APT package version, for example 1.36.9-1.1.")
a, b = tuple(map(int, old.groups())), tuple(map(int, new.groups()))
if b <= a or b[1] not in (a[1], a[1] + 1):
    sys.exit("Target must be newer, within the same minor or the next minor.")
print("v" + ".".join(map(str, b)))
PY
}
