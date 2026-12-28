#!/usr/bin/env bash
# Prerequisites: root, Ubuntu, access to get.helm.sh.
source "$(dirname "$0")/../lib/common.sh"
require_root; require_os
if command -v helm >/dev/null && [[ $(helm version --template '{{.Version}}') == "$HELM_VERSION" ]]; then
  helm version; exit 0
fi
[[ $HELM_VERSION =~ ^v4\.[0-9]+\.[0-9]+$ ]] || die "Set a pinned Helm 4 release."
apt-get update
apt-get install -y curl ca-certificates tar gzip
case $(uname -m) in x86_64) arch=amd64 ;; aarch64) arch=arm64 ;; *) die "Unsupported Helm architecture." ;; esac
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
archive="helm-$HELM_VERSION-linux-$arch.tar.gz"
cd "$tmp"
curl -fsSLO --retry 3 "https://get.helm.sh/$archive"
curl -fsSL --retry 3 "https://get.helm.sh/$archive.sha256sum" -o checksum
printf '%s  %s\n' "$(awk 'NR==1 {print $1}' checksum)" "$archive" | sha256sum -c -
tar -xzf "$archive"
install -m 0755 "linux-$arch/helm" /usr/local/bin/helm
helm version
