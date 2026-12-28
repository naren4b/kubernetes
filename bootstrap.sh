#!/usr/bin/env bash
# BEGIN GIST BOOTSTRAP (copy this entire file, including the shebang)
# Bootstrap a fresh Ubuntu lab from the default or selected version branch.
# Usage: bash bootstrap.sh [K8S_MINOR] [API_SERVER_ENDPOINT]
set -Eeuo pipefail

main() {
  local repo=https://github.com/naren4b/kubernetes.git
  local directory="${LAB_DIR:-$HOME/kubernetes}"
  local admin_user="${LAB_USER:-${SUDO_USER:-$(id -un)}}"
  local minor="${1:-${K8S_MINOR:-}}"
  local ref=main
  if [[ -n $minor ]]; then
    case "$minor" in v1.35|v1.36|v1.37) ref=$minor ;; *) echo "Choose v1.35, v1.36 or v1.37." >&2; return 2 ;; esac
  fi
  local api_hostname="${2:-${API_SERVER_HOSTNAME:-}}"
  local -a elevate=() settings=()
  [[ $# -le 2 ]] || { echo 'Usage: bootstrap.sh [K8S_MINOR] [API_SERVER_ENDPOINT]' >&2; return 2; }
  source /etc/os-release
  [[ $ID == ubuntu ]] || {
    echo 'Use Ubuntu with APT and systemd.' >&2; return 1;
  }
  getent passwd "$admin_user" >/dev/null || { echo "Unknown administrator: $admin_user" >&2; return 1; }
  [[ ! -e $directory && ! -L $directory ]] || {
    echo "Directory already exists: $directory. Inspect it and resume manually; nothing overwritten." >&2; return 1;
  }
  local default_api_hostname
  default_api_hostname=$(hostname)
  # Prompt only when running interactively without an explicit endpoint.
  if [[ $# -lt 2 && -z $api_hostname && -t 0 ]]; then
    read -r -p "Kubernetes API endpoint (public IPv4, hostname or https://host:6443) [$default_api_hostname]: " api_hostname || return 1
  fi
  api_hostname=${api_hostname:-$default_api_hostname}
  if [[ -n $api_hostname ]]; then
    api_hostname=${api_hostname#https://}
    api_hostname=${api_hostname%/}
    api_hostname=${api_hostname%:6443}
    [[ $api_hostname =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]*$ ]] || {
      echo "Use an IPv4 address, hostname or HTTPS endpoint on port 6443." >&2; return 2;
    }
    printf 'Selected API host: %s\n' "$api_hostname"
  fi
  local provider="${CNI:-}"
  if [[ -z $provider && -t 0 ]]; then
    read -r -p "CNI [cilium] (cilium/calico): " provider || return 1
  fi
  provider=${provider:-cilium}
  case "$provider" in
    calico) ;;
    cilium) [[ $minor != v1.37 ]] || { echo "Cilium is not validated on v1.37; use CNI=calico." >&2; return 2; } ;;
    *) echo "Choose CNI=cilium or CNI=calico." >&2; return 2 ;;
  esac
  if (( EUID != 0 )); then
    command -v sudo >/dev/null || { echo 'sudo is required.' >&2; return 1; }
    elevate=(sudo)
  fi
  # Only install Git if needed. The repository pre-check installs other tools.
  if ! command -v git >/dev/null; then
    "${elevate[@]}" env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=l apt-get update
    "${elevate[@]}" env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=l apt-get install -y git ca-certificates
  fi
  git clone --depth 1 --branch "$ref" "$repo" "$directory"
  cd "$directory"
  printf 'Repository revision: %s\n' "$(git rev-parse HEAD)"
  [[ -f install.sh && -f Makefile ]] || { echo 'Required installer files are missing.' >&2; return 1; }
  settings=("LAB_USER=$admin_user" "CLUSTER_MODE=single-node")
  [[ -z $minor ]] || settings+=("K8S_MINOR=$minor")
  [[ -z $api_hostname ]] || settings+=("API_SERVER_HOSTNAME=$api_hostname")
  settings+=("CNI=$provider")
  [[ -z ${K8S_PACKAGE_VERSION:-} ]] || settings+=("K8S_PACKAGE_VERSION=$K8S_PACKAGE_VERSION")
  [[ -z ${NODE_IP:-} ]] || settings+=("NODE_IP=$NODE_IP")
  [[ -z ${WAIT_TIMEOUT:-} ]] || settings+=("WAIT_TIMEOUT=$WAIT_TIMEOUT")
  "${elevate[@]}" env "${settings[@]}" bash install.sh
  "${elevate[@]}" env "${settings[@]}" make install
  printf 'Installation complete. Repository: %s\n' "$directory"
  printf 'As %s, open an interactive Bash shell and run: source ~/.bashrc; kubectl get nodes\n' "$admin_user"
}

# Calling main last prevents an incomplete downloaded function from running.
main "$@"

# END GIST BOOTSTRAP
