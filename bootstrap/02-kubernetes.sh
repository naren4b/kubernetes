#!/usr/bin/env bash
# Prerequisites: prepared node, healthy containerd, access to pkgs.k8s.io.
source "$(dirname "$0")/../lib/common.sh"
require_root; require_os; fresh_node; need curl gpg jq
[[ $K8S_MINOR =~ ^v1\.[0-9]+$ ]] || die "Invalid K8S_MINOR."
systemctl is-active --quiet containerd
install -d -m 0755 /etc/apt/keyrings
curl -fsSL --retry 3 "https://pkgs.k8s.io/core:/stable:/${K8S_MINOR}/deb/Release.key" | gpg --batch --yes --dearmor -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg
chmod 0644 /etc/apt/keyrings/kubernetes-apt-keyring.gpg
printf 'deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/%s/deb/ /\n' "$K8S_MINOR" >/etc/apt/sources.list.d/kubernetes.list
apt-get update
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
