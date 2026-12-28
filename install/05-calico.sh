#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

stage_main() (
require_root; require_api; need curl jq python3
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
base="https://raw.githubusercontent.com/projectcalico/calico/${CALICO_VERSION}/manifests"
for manifest in calico-v3-crds.yaml calico.yaml; do
  curl -fsSL --retry 3 "$base/$manifest" -o "$tmp/$manifest"
done
python3 - "$tmp/calico.yaml" "$POD_CIDR" <<'PYCODE'
from pathlib import Path
import ipaddress, re, sys
p=Path(sys.argv[1])
cidr=str(ipaddress.IPv4Network(sys.argv[2]))
s=p.read_text()
pattern=r'(?m)^( +)# - name: CALICO_IPV4POOL_CIDR\n +#   value: "[^"]+"$'
s,count=re.subn(pattern,lambda m: m[1]+'- name: CALICO_IPV4POOL_CIDR\n'+m[1]+'  value: "'+cidr+'"',s)
if count != 1:
    raise SystemExit('Calico manifest pool setting changed; review pinned release')
p.write_text(s)
PYCODE
# The pinned bundled calico.yaml declares the legacy backing IPPool CRD.
# Reject a changed pool before applying the manifest to an existing cluster.
if k get crd ippools.crd.projectcalico.org >/dev/null 2>&1; then
  existing=$(k get ippools.crd.projectcalico.org -o json)
  jq -e --arg cidr "$POD_CIDR" 'all(.items[]; .spec.cidr == $cidr)' <<<"$existing" >/dev/null ||
    die "Existing Calico IP pool differs; reset cluster rather than changing a live pool."
fi
k apply --server-side -f "$tmp/calico-v3-crds.yaml"
k apply -f "$tmp/calico.yaml"
k wait --for=condition=Established crd/ippools.crd.projectcalico.org --timeout="$WAIT_TIMEOUT"
k -n kube-system rollout status daemonset/calico-node --timeout="$WAIT_TIMEOUT"
pools=$(k get ippools.crd.projectcalico.org -o json)
jq -e --arg cidr "$POD_CIDR" '(.items | length > 0) and all(.items[]; .spec.cidr == $cidr)' <<<"$pools" >/dev/null ||
  die "Calico pool missing or does not match POD_CIDR."
if [[ $CLUSTER_MODE == single-node ]]; then
  k wait --for=condition=Ready node/"$NODE_NAME" --timeout="$WAIT_TIMEOUT"
  wait_core_networking
  k -n kube-system wait --for=condition=Ready --timeout="$WAIT_TIMEOUT" \
    "pod/kube-apiserver-$NODE_NAME" "pod/kube-controller-manager-$NODE_NAME" \
    "pod/kube-scheduler-$NODE_NAME" "pod/etcd-$NODE_NAME"
  echo "Core Kubernetes and Calico workloads ready."
else
  echo "After adding an eligible worker, run make test to verify core networking, including Calico webhooks."
fi
check_anonymous_rbac
)
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  run_logged_stage "05-calico" "$0" "$@"
fi
