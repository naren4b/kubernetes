#!/usr/bin/env bash
# Shared Kubernetes package repository setup. Caller must be root.
configure_kubernetes_repo() {
  local minor=$1
  [[ $minor =~ ^v1\.[0-9]+$ ]] || die "Invalid Kubernetes minor."
  install -d -m 0755 /etc/apt/keyrings
  curl -fsSL --retry 3 "https://pkgs.k8s.io/core:/stable:${minor}/deb/Release.key" | gpg --batch --yes --dearmor -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg
  chmod 0644 /etc/apt/keyrings/kubernetes-apt-keyring.gpg
  printf 'deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/%s/deb/ /\n' "$minor" >/etc/apt/sources.list.d/kubernetes.list
  apt-get update
}
