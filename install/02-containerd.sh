#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

stage_main() (
require_root; require_os; fresh_node; need python3
if dpkg-query -W -f='${Status}' containerd.io 2>/dev/null | grep -qx 'install ok installed'; then
  apt-get install -y containerd.io
else
  apt-get install -y containerd
fi
install -d /etc/containerd
if [[ -f /etc/containerd/config.toml && ! -e /etc/containerd/config.toml.k8s-lab.bak ]]; then
  cp -a /etc/containerd/config.toml /etc/containerd/config.toml.k8s-lab.bak
fi
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
containerd config default >"$tmp"
python3 - "$tmp" <<'PY'
from pathlib import Path
import sys
try:
    import tomllib
except ModuleNotFoundError:
    import tomli as tomllib
p=Path(sys.argv[1])
s=p.read_text().replace('SystemdCgroup = false','SystemdCgroup = true')
d=tomllib.loads(s)
plugins=d['plugins']
cri=plugins.get('io.containerd.cri.v1.runtime',plugins.get('io.containerd.grpc.v1.cri'))
if cri is None or 'cri' in d.get('disabled_plugins',[]) or not cri['containerd']['runtimes']['runc']['options']['SystemdCgroup']:
    raise SystemExit('CRI with systemd cgroups is required')
p.write_text(s)
PY
install -m 0644 "$tmp" /etc/containerd/config.toml
systemctl enable --now containerd
systemctl restart containerd
systemctl is-active containerd
)
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  run_logged_stage "02-containerd" "$0" "$@"
fi
