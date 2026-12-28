#!/usr/bin/env bash
# Prerequisites: ready API and pinned Helm. Gateway API optional.
source "$(dirname "$0")/../lib/common.sh"
require_root; require_api; need helm
args=( --set crds.enabled=true )
if k get crd gateways.gateway.networking.k8s.io >/dev/null 2>&1; then
  args+=( --set config.gatewayAPI.enabled=true )
fi
h upgrade --install cert-manager oci://quay.io/jetstack/charts/cert-manager --version "$CERT_MANAGER_VERSION" \
  --namespace cert-manager --create-namespace "${args[@]}" --wait --timeout "$WAIT_TIMEOUT"
k -n cert-manager get pods
