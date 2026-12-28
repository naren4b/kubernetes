#!/usr/bin/env bash
# Offline test with a mocked Kubernetes API. No cluster or host changes.
set -Eeuo pipefail
cd "$(dirname "$0")/.."
source install/05-calico.sh
mock=$(mktemp -d)
trap 'rm -rf "$mock"' EXIT
k() {
  if [[ $* == "-n kube-system get secret calico-webhooks-tls --ignore-not-found -o name" ]]; then
    if [[ -f $mock/tls.crt ]]; then echo secret/calico-webhooks-tls; fi
    return 0
  elif [[ $* == "-n kube-system create secret generic calico-webhooks-tls "* ]]; then
    [[ ! -e $mock/tls.crt ]]
    for arg in "$@"; do
      case "$arg" in
        --from-file=*) file=${arg#--from-file=}; cp "${file#*=}" "$mock/${file%%=*}" ;;
      esac
    done
  elif [[ $* == *"jsonpath={.data.ca\\.crt}" ]]; then
    base64 -w0 "$mock/ca.crt"
  elif [[ $* == *"jsonpath={.data.tls\\.crt}" ]]; then
    base64 -w0 "$mock/tls.crt"
  elif [[ $* == "get validatingwebhookconfiguration calico-webhooks -o json" ]]; then
    echo '{"webhooks":[{"clientConfig":{"service":{"name":"calico-webhooks","namespace":"kube-system"}}},{"clientConfig":{"service":{"name":"calico-webhooks","namespace":"kube-system"}}}]}'
  elif [[ $* == "patch validatingwebhookconfiguration calico-webhooks --field-manager=kubectl --type=json -p "* ]]; then
    printf '%s' "${@: -1}" > "$mock/patch.json"
  else
    echo "Unexpected mock request" >&2
    return 1
  fi
}
ensure_calico_webhook_tls
original=$(sha256sum "$mock/tls.crt")
jq -e --arg ca "$(base64 -w0 "$mock/ca.crt")" '
  length == 2 and .[0].path == "/webhooks/0/clientConfig/caBundle" and
  .[1].path == "/webhooks/1/clientConfig/caBundle" and all(.[]; .value == $ca)
' "$mock/patch.json" >/dev/null
ensure_calico_webhook_tls
[[ $(sha256sum "$mock/tls.crt") == "$original" ]]
rm "$mock/ca.crt"
if ( ensure_calico_webhook_tls ); then
  echo "Accepted existing Secret without its CA" >&2
  exit 1
fi
echo "Calico webhook TLS tests passed."
