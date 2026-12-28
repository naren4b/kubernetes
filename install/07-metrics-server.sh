#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

stage_main() (
require_root; require_api; need curl jq openssl python3 base64
detect_ip
# kubeadm requests a serving certificate with the authenticated node identity.
# Approve only a pending, validated CSR for the local node's IP and DNS names.
for ((attempt=0; attempt<60; attempt++)); do
  if openssl verify -CAfile /etc/kubernetes/pki/ca.crt -purpose sslserver -verify_ip "$NODE_IP" \
    /var/lib/kubelet/pki/kubelet-server-current.pem >/dev/null 2>&1; then break; fi
  names=$(k get csr -o json | python3 "$LAB_ROOT/lib/metrics_csr.py" "$NODE_NAME" "$NODE_IP" "$(hostname)" "$(hostname -f 2>/dev/null || hostname)")
  while IFS= read -r csr; do
    [[ -z $csr ]] || k certificate approve "$csr"
  done <<<"$names"
  sleep 2
done
openssl verify -CAfile /etc/kubernetes/pki/ca.crt -purpose sslserver -verify_ip "$NODE_IP" \
  /var/lib/kubelet/pki/kubelet-server-current.pem >/dev/null ||
  die "Trusted kubelet serving certificate not available; inspect local serving CSRs. Do not bypass TLS."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
umask 077
dns=metrics-server.kube-system.svc
if [[ -z $(k -n kube-system get secret metrics-server-tls --ignore-not-found -o name) ]]; then
  openssl genrsa -out "$tmp/ca.key" 2048
  openssl req -x509 -new -key "$tmp/ca.key" -days 3650 -subj "/CN=metrics-server-ca" -out "$tmp/ca.crt" \
    -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign"
  openssl genrsa -out "$tmp/tls.key" 2048
  openssl req -new -key "$tmp/tls.key" -subj "/CN=$dns" -out "$tmp/tls.csr"
  printf 'basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\nsubjectAltName=DNS:%s,DNS:%s.cluster.local\n' "$dns" "$dns" >"$tmp/leaf.conf"
  openssl x509 -req -in "$tmp/tls.csr" -CA "$tmp/ca.crt" -CAkey "$tmp/ca.key" -CAcreateserial -days 365 \
    -extfile "$tmp/leaf.conf" -out "$tmp/tls.crt"
  k -n kube-system create secret generic metrics-server-tls --type=kubernetes.io/tls \
    --from-file="tls.crt=$tmp/tls.crt" --from-file="tls.key=$tmp/tls.key" --from-file="ca.crt=$tmp/ca.crt"
else
  k -n kube-system get secret metrics-server-tls -o 'jsonpath={.data.ca\.crt}' | base64 -d >"$tmp/ca.crt"
  k -n kube-system get secret metrics-server-tls -o 'jsonpath={.data.tls\.crt}' | base64 -d >"$tmp/tls.crt"
fi
openssl verify -CAfile "$tmp/ca.crt" -purpose sslserver -verify_hostname "$dns" "$tmp/tls.crt" >/dev/null ||
  die "Metrics Server TLS Secret is invalid or expired; repair it before retrying."
curl -fsSL --retry 3 "https://github.com/kubernetes-sigs/metrics-server/releases/download/$METRICS_SERVER_VERSION/components.yaml" -o "$tmp/components.yaml"
python3 "$LAB_ROOT/lib/metrics_manifest.py" "$tmp/components.yaml" "$tmp/ca.crt" >"$tmp/resolved.yaml"
k apply --server-side -f "$tmp/resolved.yaml"
if [[ $CLUSTER_MODE == single-node ]]; then
  k -n kube-system rollout status deployment/metrics-server --timeout="$WAIT_TIMEOUT"
  k wait --for=condition=Available apiservice/v1beta1.metrics.k8s.io --timeout="$WAIT_TIMEOUT"
  for ((attempt=0; attempt<30; attempt++)); do
    if k top nodes; then exit 0; fi
    sleep 2
  done
  die "Metrics API is available but node metrics have not arrived; inspect Metrics Server logs."
else
  echo "Metrics Server installed. After workers join, verify their serving CSRs before approving them."
fi
)
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  run_logged_stage "07-metrics-server" "$0" "$@"
fi
