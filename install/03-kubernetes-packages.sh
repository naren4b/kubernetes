#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

stage_main() (
require_root; require_os; fresh_node; need curl gpg jq
[[ $K8S_MINOR =~ ^v1\.[0-9]+$ ]] || die "Invalid K8S_MINOR."
systemctl is-active --quiet containerd
configure_kubernetes_repo "$K8S_MINOR"
installed=$(dpkg-query -W -f='${Version}' kubeadm 2>/dev/null || true)
version=${K8S_PACKAGE_VERSION:-${installed:-$DEFAULT_K8S_PACKAGE_VERSION}}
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
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  run_logged_stage "03-kubernetes-packages" "$0" "$@"
fi
