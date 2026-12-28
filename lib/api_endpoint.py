#!/usr/bin/env python3
"""Validate API DNS and manage only our own host mapping for public nip.io names."""

import ipaddress
import os
from pathlib import Path
import re
import socket
import stat
import sys
import tempfile

MARKER = "# kubernetes-lab-managed-api"


def public_nip_ip(host):
    match = re.fullmatch(r"([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+)\.nip\.io", host.lower())
    if not match:
        return None
    try:
        address = ipaddress.IPv4Address(match[1])
    except ValueError:
        return None
    if address.is_global and not address.is_multicast and not address.is_reserved:
        return str(address)
    return None


def resolve(host, port):
    return {entry[4][0] for entry in socket.getaddrinfo(host, int(port), socket.AF_INET)}


def needs_private_mapping(node_ip, host, port, role):
    addresses = resolve(host, port)
    if role == "worker":
        if len(addresses) != 1 or node_ip in addresses:
            raise ValueError("Worker needs the existing control-plane hostname, not its own.")
        return False
    if addresses == {node_ip}:
        return False
    public = public_nip_ip(host)
    if public and addresses == {public}:
        return True
    raise ValueError(f"{host} must resolve to {node_ip} or a matching public IPv4 nip.io address.")


def replace_hosts(path, content):
    # Preserve file ownership and mode; refuse symlinks and non-regular files.
    info = path.lstat()
    if not stat.S_ISREG(info.st_mode):
        raise ValueError(f"Refusing to replace non-regular hosts file: {path}")
    fd, temporary = tempfile.mkstemp(prefix=".kubernetes-lab-hosts-", dir=path.parent)
    try:
        with os.fdopen(fd, "w") as output:
            os.fchown(output.fileno(), info.st_uid, info.st_gid)
            os.fchmod(output.fileno(), stat.S_IMODE(info.st_mode))
            output.write(content)
            output.flush()
            os.fsync(output.fileno())
        os.replace(temporary, path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def configure(node_ip, host, port, hosts, record):
    if not needs_private_mapping(node_ip, host, port, "control-plane"):
        return
    existing = hosts.read_text()
    for line in existing.splitlines():
        names = line.split("#", 1)[0].split()[1:]
        if host.lower() in {name.lower() for name in names}:
            raise ValueError(f"Existing hosts entry for {host}; review it before retrying.")
    if record.exists():
        raise ValueError("Previous lab API mapping record exists; inspect or reset the owned lab.")
    line = f"{node_ip} {host} {MARKER}"
    record.write_text(line + "\n")
    record.chmod(0o600)
    updated = existing + ("\n" if existing and not existing.endswith("\n") else "") + line + "\n"
    replace_hosts(hosts, updated)
    if resolve(host, port) != {node_ip}:
        raise ValueError(f"{host} does not resolve to the private node IP after the mapping.")
    print(f"Local API hostname mapping: {host} -> {node_ip}")


def reset(hosts, record):
    if not record.exists():
        return
    line = record.read_text().rstrip("\n")
    original = hosts.read_text()
    lines = original.splitlines(keepends=True)
    if lines.count(line + "\n") == 1 and line.endswith(" " + MARKER):
        updated = "".join(item for item in lines if item != line + "\n")
        replace_hosts(hosts, updated)
        record.unlink()
        print("Removed the lab-owned API hostname mapping.")
    else:
        print("Lab API hostname mapping changed or missing; preserving hosts file and ownership record.")


def main():
    action = sys.argv[1]
    if action == "reset":
        hosts, record = map(Path, sys.argv[2:])
        reset(hosts, record)
        return
    node_ip, host, port = sys.argv[2:5]
    if action == "check":
        if needs_private_mapping(node_ip, host, port, sys.argv[5]):
            print(f"Public API hostname {host} will be mapped locally to {node_ip}.")
    elif action == "configure":
        hosts, record = map(Path, sys.argv[5:])
        configure(node_ip, host, port, hosts, record)
    else:
        raise ValueError("Unknown API endpoint action.")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError) as error:
        sys.exit(str(error))
