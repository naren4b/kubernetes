#!/usr/bin/env bash
# Shared prerequisites, settings and safety checks; source from a lab script.
set -Eeuo pipefail
trap 'printf "Lab command failed at %s:%s\n" "${BASH_SOURCE[0]}" "$LINENO" >&2' ERR
LAB_ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$LAB_ROOT/lab.conf"
export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=l
LAB_USER=${SUDO_USER:-$(id -un)}
LAB_HOME=$(getent passwd "$LAB_USER" | cut -d: -f6)
die() { echo "$*" >&2; exit 1; }
require_root() { [[ $EUID == 0 ]] || die "Run with sudo."; }
require_os() {
  source /etc/os-release
  [[ $ID == "$OS_ID" && $VERSION_ID == "$OS_VERSION" ]] || die "Use Ubuntu $OS_VERSION."
}
need() { local cmd; for cmd in "$@"; do command -v "$cmd" >/dev/null || die "Missing prerequisite: $cmd"; done; }
require_owned() { [[ -f $LAB_STATE_DIR/owned ]] || die "No lab ownership marker; unmanaged cluster refused."; }
require_control_plane() { require_owned; [[ -f $ADMIN ]] || die "Run on the lab control plane."; }
k() { kubectl --kubeconfig="$ADMIN" "$@"; }
h() { helm --kubeconfig="$ADMIN" "$@"; }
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
import ipaddress, json, re, socket, subprocess, sys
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
addresses = {a[4][0] for a in socket.getaddrinfo(host,int(port),socket.AF_INET)}
if role == 'control-plane' and addresses != {ip}:
    raise SystemExit(f"{host} must resolve only to {ip}; configure DNS or /etc/hosts first")
if role == 'worker' and (len(addresses) != 1 or ip in addresses):
    raise SystemExit("Worker needs the existing control-plane hostname, not its own")
nets = [ipaddress.IPv4Network(x) for x in (pod,svc)]
if nets[0].overlaps(nets[1]):
    raise SystemExit("Pod and Service CIDRs overlap")
for route in ([] if route_check == 'skip-routes' else json.loads(subprocess.check_output(['ip','-j','-4','route','show','table','all']))):
    dst = route.get('dst','default')
    if dst != 'default' and any(n.overlaps(ipaddress.IPv4Network(dst,strict=False)) for n in nets):
        raise SystemExit(f"Cluster CIDR overlaps host route {dst}")
PY
}
preflight() {
  require_root; require_os; need python3 ip systemctl
  fresh_node
  [[ $(nproc) -ge $MIN_CPU ]] || die "Need at least $MIN_CPU CPUs."
  [[ $(awk '/^MemTotal:/ {print int($2/1024)}' /proc/meminfo) -ge $MIN_RAM_MIB ]] || die "Insufficient memory."
  [[ $(df -Pk / | awk 'NR==2 {print int($4/1048576)}') -ge $MIN_FREE_DISK_GIB ]] || die "Insufficient free root disk."
  if command -v ufw >/dev/null && ufw status | grep -q '^Status: active'; then
    die "Active UFW: review Kubernetes networking before installation; firewall is not changed."
  fi
  check_network "$1"
}
