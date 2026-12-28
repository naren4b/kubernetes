#!/usr/bin/env bash
# Offline tests. Never invokes installation, upgrade, reset, or cloud operations.
set -Eeuo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
while IFS= read -r -d '' script; do bash -n "$script"; done < <(find bootstrap operations lib tests -name '*.sh' -print0)
for script in lab.conf install-kubernetes.sh upgrade-kubernetes.sh; do bash -n "$script"; done
bash install-kubernetes.sh help
for action in reset reinstall unsupported; do
  if bash bootstrap/cluster.sh "$action"; then echo "Invalid action accepted: $action"; exit 1; fi
done
if bash upgrade-kubernetes.sh 1.36.9-1.1; then echo 'Upgrade accepted without confirmation'; exit 1; fi
if make upgrade CONFIRM=no UPGRADE_PACKAGE_VERSION=1.36.9-1.1 >/dev/null 2>&1; then echo 'Make upgrade accepted without confirmation'; exit 1; fi
if make upgrade CONFIRM=yes UPGRADE_PACKAGE_VERSION= >/dev/null 2>&1; then echo 'Make upgrade accepted without version'; exit 1; fi
if make destroy CONFIRM=no >/dev/null 2>&1; then echo 'Make destroy accepted without confirmation'; exit 1; fi
NODE_IP=192.0.2.5 HTTP_HOST_PORT=8080 bash -c 'source lab.conf; [[ $NODE_IP == 192.0.2.5 && $HTTP_HOST_PORT == 8080 && $CLUSTER_MODE == single-node ]]'
env -u SSH_PORT -u API_SERVER_PORT -u HTTP_HOST_PORT -u HTTPS_HOST_PORT bash -c 'source lab.conf; [[ $SSH_PORT == 22 && $API_SERVER_PORT == 6443 && $HTTP_HOST_PORT == 80 && $HTTPS_HOST_PORT == 443 ]]'
source lib/upgrade-version.sh
[[ $(upgrade_target v1.36.8 1.36.9-1.1) == v1.36.9 ]]
[[ $(upgrade_target v1.36.8 1.37.0-1.1) == v1.37.0 ]]
for version in 1.36.8-1.1 1.36.7-1.1 1.35.9-1.1 1.38.0-1.1 1.37.0 1.37.0-rc.1 latest; do
  if upgrade_target v1.36.8 "$version"; then echo "Invalid upgrade accepted: $version"; exit 1; fi
done
for target in install cluster worker join-token status test security troubleshoot restart; do make -n "$target" >/dev/null; done
make -n upgrade CONFIRM=yes UPGRADE_PACKAGE_VERSION=1.36.9-1.1 >/dev/null
make -n destroy CONFIRM=yes >/dev/null
make -n reinstall CONFIRM=yes >/dev/null
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bootstrap" "$tmp/operations"
cp install-kubernetes.sh upgrade-kubernetes.sh "$tmp/"
printf '%s\n' 'printf "%s\n" "${@:-install}"' > "$tmp/bootstrap/cluster.sh"
printf '%s\n' 'printf "%s\n" "$@"' > "$tmp/operations/upgrade.sh"
result=$(bash "$tmp/install-kubernetes.sh")
[[ $result == install ]]
result=$(bash "$tmp/upgrade-kubernetes.sh" 1.36.9-1.1 --yes)
[[ $result == "$(printf '1.36.9-1.1\n--yes')" ]]
[[ ! -d addons && ! -d labs ]]
echo 'Offline lifecycle checks passed.'
