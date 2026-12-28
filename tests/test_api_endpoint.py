#!/usr/bin/env python3
"""Offline endpoint tests; never use actual DNS or /etc/hosts."""
from pathlib import Path
import sys
import tempfile
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "lib"))
import api_endpoint as api

node = "172.31.2.132"
public = "8.8.8.8"  # Synthetic DNS result; no network requests.
hostname = public + ".nip.io"
assert api.public_nip_ip(hostname) == public
for invalid in ("192.168.1.1.nip.io", "224.0.0.1.nip.io", "999.1.1.1.nip.io", hostname + ".example.com"):
    assert api.public_nip_ip(invalid) is None

with patch.object(api, "resolve", return_value={node}):
    assert not api.needs_private_mapping(node, "internal.example", "6443", "control-plane")
with patch.object(api, "resolve", return_value={public}):
    assert api.needs_private_mapping(node, hostname, "6443", "control-plane")
    assert not api.needs_private_mapping(node, hostname, "6443", "worker")
    try:
        api.needs_private_mapping(node, "unrelated.example", "6443", "control-plane")
    except ValueError:
        pass
    else:
        raise AssertionError("Non-nip external DNS accepted")
with patch.object(api, "resolve", return_value={"1.1.1.1"}):
    try:
        api.needs_private_mapping(node, hostname, "6443", "control-plane")
    except ValueError:
        pass
    else:
        raise AssertionError("Mismatched public DNS accepted")

with tempfile.TemporaryDirectory() as tmp:
    hosts, record = Path(tmp) / "hosts", Path(tmp) / "record"
    baseline = "127.0.0.1 localhost\n"
    hosts.write_text(baseline)
    hosts.chmod(0o644)
    with patch.object(api, "resolve", side_effect=[{public}, {node}]):
        api.configure(node, hostname, "6443", hosts, record)
    expected = f"{node} {hostname} {api.MARKER}\n"
    assert hosts.read_text() == baseline + expected
    assert record.read_text() == expected
    assert hosts.stat().st_mode & 0o777 == 0o644
    assert record.stat().st_mode & 0o777 == 0o600
    with patch.object(api, "resolve", return_value={node}):
        api.configure(node, hostname, "6443", hosts, record)
    assert hosts.read_text() == baseline + expected
    api.reset(hosts, record)
    assert hosts.read_text() == baseline and not record.exists()
    hosts.write_text(baseline + f"1.1.1.1 {hostname}\n")
    with patch.object(api, "resolve", return_value={public}):
        try:
            api.configure(node, hostname, "6443", hosts, record)
        except ValueError:
            pass
        else:
            raise AssertionError("Existing mapping overwritten")
    assert not record.exists()
    record.write_text(expected)
    before = hosts.read_text()
    api.reset(hosts, record)
    assert hosts.read_text() == before and record.exists()
print("Offline API endpoint checks passed.")
