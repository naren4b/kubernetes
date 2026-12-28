#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

stage_main() (
require_root; require_api; need curl jq tar sha256sum dpkg
require_cni_provider cilium
# Download a pinned Helm binary to a private temporary directory only.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
arch=$(dpkg --print-architecture)
[[ $arch == amd64 || $arch == arm64 ]] || die "Cilium bootstrap supports amd64 and arm64."
archive="helm-$HELM_VERSION-linux-$arch.tar.gz"
curl -fsSL --retry 3 "https://get.helm.sh/$archive" -o "$tmp/$archive"
curl -fsSL --retry 3 "https://get.helm.sh/$archive.sha256sum" -o "$tmp/$archive.sha256sum"
(cd "$tmp" && sha256sum -c "$archive.sha256sum")
tar -xzf "$tmp/$archive" -C "$tmp" "linux-$arch/helm"
helm="$tmp/linux-$arch/helm"
# Use kubeadm's Node PodCIDRs and retain kube-proxy for a like-for-like CNI comparison.
existing=$("$helm" --kubeconfig "$ADMIN" -n kube-system list --filter '^cilium$' -o json)
if jq -e 'length > 0' <<<"$existing" >/dev/null; then
  jq -e --arg chart "cilium-$CILIUM_VERSION" 'length == 1 and .[0].chart == $chart and .[0].status == "deployed"' <<<"$existing" >/dev/null ||
    die "Existing Cilium release is not the pinned deployed version; inspect before retrying."
else
  "$helm" --kubeconfig "$ADMIN" -n kube-system install cilium oci://quay.io/cilium/charts/cilium \
    --version "$CILIUM_VERSION" --set ipam.mode=kubernetes --set kubeProxyReplacement=false \
    --set operator.replicas=1 --set hubble.enabled=true --set hubble.relay.enabled=false --set hubble.ui.enabled=false
fi
if [[ $CLUSTER_MODE == single-node ]]; then
  k wait --for=condition=Ready node/"$NODE_NAME" --timeout="$WAIT_TIMEOUT"
  wait_core_networking
  k -n kube-system wait --for=condition=Ready --timeout="$WAIT_TIMEOUT" \
    "pod/kube-apiserver-$NODE_NAME" "pod/kube-controller-manager-$NODE_NAME" \
    "pod/kube-scheduler-$NODE_NAME" "pod/etcd-$NODE_NAME"
  echo "Core Kubernetes and Cilium workloads ready."
else
  echo "After adding an eligible worker, run make test to verify core networking."
fi
check_anonymous_rbac
)
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  run_logged_stage "05-cilium" "$0" "$@"
fi
