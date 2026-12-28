#!/usr/bin/env bash
# Prerequisites: owned control plane, ready API, Helm, selected Ready gateway node.
# Both modes share a release; gateway mode enables both providers.
source "$(dirname "$0")/../lib/common.sh"
MODE=${1:-gateway}
[[ $MODE == ingress || $MODE == gateway ]] || die "Use ingress or gateway."
require_root; require_api; need helm jq ss
[[ $HTTP_HOST_PORT =~ ^[1-9][0-9]{0,4}$ && $HTTPS_HOST_PORT =~ ^[1-9][0-9]{0,4}$ ]] || die "Invalid host ports."
(( HTTP_HOST_PORT >= 1 && HTTP_HOST_PORT <= 65535 && HTTPS_HOST_PORT >= 1 && HTTPS_HOST_PORT <= 65535 && HTTP_HOST_PORT != HTTPS_HOST_PORT )) || die "Invalid host ports."
k wait --for=condition=Ready "node/$GATEWAY_NODE" --timeout="$WAIT_TIMEOUT"
other=$(k get ingressclass -o json | jq -r '.items[] | select(.metadata.name != "traefik" and .metadata.annotations["ingressclass.kubernetes.io/is-default-class"] == "true") | .metadata.name')
[[ -z $other ]] || die "Another default IngressClass exists: $other"
# For remote gateway nodes, the operator must check local listening sockets there.
if [[ $GATEWAY_NODE == "$NODE_NAME" ]]; then
  for port in "$HTTP_HOST_PORT" "$HTTPS_HOST_PORT"; do
    [[ -z $(ss -H -ltn "sport = :$port") ]] || die "Host TCP port $port already has a listener."
  done
else
  echo "Ensure TCP ports $HTTP_HOST_PORT/$HTTPS_HOST_PORT are free on $GATEWAY_NODE."
fi
# A hostPort may be implemented using NAT without appearing in ss.
k get pods -A -o json | jq -e --arg node "$GATEWAY_NODE" --argjson http "$HTTP_HOST_PORT" --argjson https "$HTTPS_HOST_PORT" '
  [ .items[] | select(.spec.nodeName == $node and .metadata.namespace != "traefik" and .status.phase != "Succeeded" and .status.phase != "Failed") |
    .spec.containers[]?.ports[]? | select(.hostPort == $http or .hostPort == $https) ] | length == 0' >/dev/null ||
    die "A pod already reserves one of the host ports."
# Match the exact hostname label; only the selected node exposes ports.
label=$(k get node "$GATEWAY_NODE" -o jsonpath='{.metadata.labels.kubernetes\.io/hostname}')
[[ -n $label ]] || die "Node has no hostname label."
gateway=false
if [[ $MODE == gateway ]]; then
  gateway=true
  k apply --server-side -f "https://github.com/kubernetes-sigs/gateway-api/releases/download/${GATEWAY_API_VERSION}/standard-install.yaml"
  for crd in gatewayclasses gateways httproutes; do
    k wait --for=condition=Established "crd/$crd.gateway.networking.k8s.io" --timeout="$WAIT_TIMEOUT"
  done
fi
args=( --namespace traefik --create-namespace --version "$TRAEFIK_CHART_VERSION"
  --set deployment.kind=DaemonSet --set service.spec.type=ClusterIP
  --set "ports.web.hostPort=$HTTP_HOST_PORT" --set "ports.websecure.hostPort=$HTTPS_HOST_PORT"
  --set ports.web.port=80 --set ports.websecure.port=443
  --set "securityContext.capabilities.add[0]=NET_BIND_SERVICE"
  --set-string "nodeSelector.kubernetes\.io/hostname=$label"
  --set ingressClass.enabled=true --set ingressClass.isDefaultClass=true
  --set providers.kubernetesIngress.enabled=true --set "providers.kubernetesGateway.enabled=$gateway"
  --set "gateway.enabled=$gateway" --set api.dashboard=false
  --set 'tolerations[0].key=node-role.kubernetes.io/control-plane'
  --set 'tolerations[0].operator=Exists' --set 'tolerations[0].effect=NoSchedule' )
if [[ $MODE == gateway ]]; then
  args+=( --set gateway.listeners.web.port=80 --set gateway.listeners.web.namespacePolicy.from=All )
  if [[ -n $GATEWAY_TLS_SECRET ]]; then
    [[ $GATEWAY_TLS_SECRET =~ ^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$ ]] || die "Invalid TLS Secret name."
    [[ $(k -n traefik get secret "$GATEWAY_TLS_SECRET" -o jsonpath='{.type}') == kubernetes.io/tls ]] || die "TLS Secret must already exist in traefik namespace."
    args+=( --set gateway.listeners.websecure.port=443 --set gateway.listeners.websecure.protocol=HTTPS
      --set gateway.listeners.websecure.mode=Terminate --set gateway.listeners.websecure.namespacePolicy.from=All
      --set-string "gateway.listeners.websecure.certificateRefs[0].name=$GATEWAY_TLS_SECRET" )
  fi
fi
h repo add traefik https://traefik.github.io/charts --force-update
h repo update traefik
h upgrade --install traefik traefik/traefik "${args[@]}" --reset-values --wait --timeout "$WAIT_TIMEOUT"
k -n traefik rollout status daemonset/traefik --timeout="$WAIT_TIMEOUT"
k -n traefik get pods,svc -o wide
if [[ $MODE == gateway ]]; then
  k wait --for=condition=Accepted gatewayclass/traefik --timeout="$WAIT_TIMEOUT"
  k -n traefik wait --for=condition=Programmed gateway/traefik-gateway --timeout="$WAIT_TIMEOUT"
  k -n traefik get gateway
  [[ -n $GATEWAY_TLS_SECRET ]] || echo "Host HTTPS port reserved; add a TLS Secret and rerun gateway for an HTTPS listener."
fi
