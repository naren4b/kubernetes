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
# Check default ports without inherited environment overrides.
env -u SSH_PORT -u API_SERVER_PORT -u HTTP_HOST_PORT -u HTTPS_HOST_PORT bash -c 'source lab.conf; [[ $SSH_PORT == 22 && $API_SERVER_PORT == 6443 && $HTTP_HOST_PORT == 80 && $HTTPS_HOST_PORT == 443 ]]'
# Exercise the old entrypoint against stubs, not the actual installer.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/labs/00-cluster-bootstrap" "$tmp/bootstrap" "$tmp/addons"
cp labs/00-cluster-bootstrap/install-kubernetes.sh "$tmp/labs/00-cluster-bootstrap/"
cat > "$tmp/bootstrap/cluster.sh" <<'STUB'
printf '%s\n' "${@:-install}"
STUB
cat > "$tmp/addons/storage.sh" <<'STUB'
echo 'Unexpected automatic storage install' >&2
exit 1
STUB
wrapper="$tmp/labs/00-cluster-bootstrap/install-kubernetes.sh"
output=$(bash "$wrapper")
[[ $output == install ]]
output=$(bash "$wrapper" install)
[[ $output == install ]]
output=$(bash "$wrapper" reinstall --yes)
[[ $output == "$(printf 'reinstall\n--yes')" ]]
for target in cluster worker join-token cli helm storage ingress gateway cert-manager status test restart; do make -n "$target" >/dev/null; done
make -n destroy CONFIRM=yes >/dev/null
make -n reinstall CONFIRM=yes >/dev/null
echo 'Offline syntax, configuration, wrapper, target and destructive confirmation checks passed.'
