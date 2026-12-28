#!/usr/bin/env bash
# Offline tests. Never invokes installation, reset, or cloud operations.
set -Eeuo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
while IFS= read -r -d '' script; do bash -n "$script"; done < <(find bootstrap addons operations lib tests labs/00-cluster-bootstrap -name '*.sh' -print0)
bash -n lab.conf
bash bootstrap/cluster.sh help
if bash bootstrap/cluster.sh reset; then echo "Reset accepted without confirmation"; exit 1; fi
if bash bootstrap/cluster.sh reinstall; then echo "Reinstall accepted without confirmation"; exit 1; fi
if bash bootstrap/cluster.sh unsupported; then echo "Unknown action accepted"; exit 1; fi
if make destroy CONFIRM=no >/dev/null 2>&1; then echo "Make destroy accepted without confirmation"; exit 1; fi
NODE_IP=192.0.2.5 HTTP_HOST_PORT=8080 bash -c 'source lab.conf; [[ $NODE_IP == 192.0.2.5 && $HTTP_HOST_PORT == 8080 && $CLUSTER_MODE == single-node ]]'
for target in cluster worker join-token cli helm storage ingress gateway cert-manager status test restart; do make -n "$target" >/dev/null; done
make -n destroy CONFIRM=yes >/dev/null
make -n reinstall CONFIRM=yes >/dev/null
echo 'Offline syntax, configuration, target and destructive confirmation checks passed.'
