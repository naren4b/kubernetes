#!/usr/bin/env bash
# Prerequisites: lab control plane, API ready, image registry access.
# A unique throwaway namespace is removed even when a test fails.
source "$(dirname "$0")/../lib/common.sh"
require_root; require_api
k wait --for=condition=Ready nodes --all --timeout="$WAIT_TIMEOUT"
k -n kube-system rollout status deployment/coredns --timeout="$WAIT_TIMEOUT"
k -n kube-system rollout status daemonset/kube-proxy --timeout="$WAIT_TIMEOUT"
ns="lab-smoke-$(date +%s)-$$"
k create namespace "$ns"
trap 'k delete namespace "$ns" --ignore-not-found --wait=false' EXIT
k -n "$ns" create deployment web --image="$TEST_WEB_IMAGE"
k -n "$ns" expose deployment web --port=80
k -n "$ns" run client --image="$TEST_CLIENT_IMAGE" --restart=Never --command -- sleep 600
k -n "$ns" rollout status deployment/web --timeout="$WAIT_TIMEOUT"
k -n "$ns" wait --for=condition=Ready pod/client --timeout="$WAIT_TIMEOUT"
k -n "$ns" exec client -- nslookup kubernetes.default.svc.cluster.local
k -n "$ns" exec client -- nslookup "web.$ns.svc.cluster.local"
k -n "$ns" exec client -- wget -qO- -T 10 "http://web.$ns.svc.cluster.local"
echo "DNS and HTTP Service checks passed."
