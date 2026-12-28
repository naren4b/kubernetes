#!/usr/bin/env bash
# Print target upstream version only for a stable patch or next minor upgrade.
upgrade_target() {
  python3 - "$1" "$2" <<'PY'
import re
import sys

current, package = sys.argv[1:]
old = re.fullmatch(r"v(1)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)", current)
new = re.fullmatch(r"(1)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)-[0-9]+(?:\.[0-9]+)*", package)
if not old or not new:
    sys.exit("Use stable versions and an exact APT package version, for example 1.36.9-1.1.")
a, b = tuple(map(int, old.groups())), tuple(map(int, new.groups()))
if b <= a or b[1] not in (a[1], a[1] + 1):
    sys.exit("Target must be newer, within the same minor or the next minor.")
print("v" + ".".join(map(str, b)))
PY
}
