#!/usr/bin/env bash
# Prerequisites: ready lab API, Calico, curl and jq.
source "$(dirname "$0")/../lib/common.sh"
require_root; require_api; need curl jq
other=$(k get storageclass -o json | jq -r '.items[] | select(.metadata.name != "local-path" and (.metadata.annotations["storageclass.kubernetes.io/is-default-class"] == "true" or .metadata.annotations["storageclass.beta.kubernetes.io/is-default-class"] == "true")) | .metadata.name')
[[ -z $other ]] || die "Other default StorageClass exists: $other"
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
curl -fsSL --retry 3 "https://raw.githubusercontent.com/rancher/local-path-provisioner/${LOCAL_PATH_VERSION}/deploy/local-path-storage.yaml" -o "$tmp"
k apply -f "$tmp"
k -n local-path-storage rollout status deployment/local-path-provisioner --timeout="$WAIT_TIMEOUT"
k annotate storageclass local-path storageclass.kubernetes.io/is-default-class=true --overwrite
k get storageclass
