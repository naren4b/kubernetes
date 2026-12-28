#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

# Create TLS for the manifest-installed admission webhooks. Reuse valid lab TLS on retry.
ensure_calico_webhook_tls() (
  umask 077
  tls_dir=$(mktemp -d)
  trap 'rm -rf "$tls_dir"' EXIT
  dns=calico-webhooks.kube-system.svc
  secret=$(k -n kube-system get secret calico-webhooks-tls --ignore-not-found -o name)
  if [[ -z $secret ]]; then
    openssl genrsa -out "$tls_dir/ca.key" 2048
    openssl req -x509 -new -key "$tls_dir/ca.key" -days 3650 \
      -subj "/CN=calico-webhooks-ca" -out "$tls_dir/ca.crt" \
      -addext "basicConstraints=critical,CA:TRUE" \
      -addext "keyUsage=critical,keyCertSign,cRLSign"
    openssl genrsa -out "$tls_dir/tls.key" 2048
    openssl req -new -key "$tls_dir/tls.key" -subj "/CN=$dns" -out "$tls_dir/tls.csr"
    cat > "$tls_dir/leaf.conf" <<EOF
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=DNS:$dns,DNS:$dns.cluster.local
EOF
    openssl x509 -req -in "$tls_dir/tls.csr" -CA "$tls_dir/ca.crt" \
      -CAkey "$tls_dir/ca.key" -CAcreateserial -days 365 \
      -extfile "$tls_dir/leaf.conf" -out "$tls_dir/tls.crt"
    k -n kube-system create secret generic calico-webhooks-tls --type=kubernetes.io/tls \
      --from-file="tls.crt=$tls_dir/tls.crt" --from-file="tls.key=$tls_dir/tls.key" \
      --from-file="ca.crt=$tls_dir/ca.crt"
  else
    # Do not overwrite certificates managed by another tool or rotate on retry.
    k -n kube-system get secret calico-webhooks-tls -o 'jsonpath={.data.ca\.crt}' |
      base64 -d > "$tls_dir/ca.crt"
    k -n kube-system get secret calico-webhooks-tls -o 'jsonpath={.data.tls\.crt}' |
      base64 -d > "$tls_dir/tls.crt"
  fi
  [[ -s $tls_dir/ca.crt && -s $tls_dir/tls.crt ]] ||
    die "Calico webhook TLS Secret is missing its CA or certificate; repair it before retrying."
  openssl verify -purpose sslserver -verify_hostname "$dns" \
    -CAfile "$tls_dir/ca.crt" "$tls_dir/tls.crt" >/dev/null ||
    die "Calico webhook TLS certificate is invalid or expired; repair the existing Secret."
  ca_bundle=$(base64 -w0 < "$tls_dir/ca.crt")
  patch=$(k get validatingwebhookconfiguration calico-webhooks -o json |
    jq -ce --arg ca "$ca_bundle" '
      [.webhooks | to_entries[] |
       select(.value.clientConfig.service.name == "calico-webhooks" and
              .value.clientConfig.service.namespace == "kube-system") |
       {op:"add",path:("/webhooks/"+(.key|tostring)+"/clientConfig/caBundle"),value:$ca}]
      | if length > 0 then . else error("Calico webhook service not found") end')
  k patch validatingwebhookconfiguration calico-webhooks --field-manager=kubectl --type=json -p "$patch"
)

stage_main() (
require_root; require_api; need curl jq python3 openssl base64
require_cni_provider calico
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
base="https://raw.githubusercontent.com/projectcalico/calico/${CALICO_VERSION}/manifests"
crd_manifest=calico-v3-crds.yaml
if [[ $(k version -o json | jq -er '.serverVersion.gitVersion') == v1.35.* ]]; then
  crd_manifest=calico-v3-crds-v1beta1.yaml
fi
for manifest in "$crd_manifest" calico.yaml; do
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
k apply --server-side --field-manager=kubectl -f "$tmp/$crd_manifest"
k apply -f "$tmp/calico.yaml"
ensure_calico_webhook_tls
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
