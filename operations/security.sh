#!/usr/bin/env bash
# Read-only baseline inspection. No credentials, secret values or private keys.
source "$(dirname "$0")/../lib/common.sh"
require_root; require_api; need kubeadm stat ss
echo '=== Certificate expiry ==='
kubeadm certs check-expiration
echo '=== Credential file permissions (metadata only) ==='
stat -c '%a %U:%G %n' "$ADMIN" /etc/kubernetes/pki/ca.key /etc/kubernetes/pki/etcd/ca.key
echo '=== Listening TCP sockets ==='
ss -ltn
echo '=== Namespace Pod Security labels ==='
k get namespaces -L pod-security.kubernetes.io/enforce,pod-security.kubernetes.io/audit,pod-security.kubernetes.io/warn
echo '=== Network policies ==='
k get networkpolicies -A
echo '=== Cluster role binding names ==='
k get clusterrolebindings -o custom-columns=NAME:.metadata.name,ROLE:.roleRef.name
echo 'Review results against docs/security.md. This is not a compliance scan.'
