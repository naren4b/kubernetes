#!/usr/bin/env python3
"""Render the pinned Metrics Server manifest without disabling TLS checks."""
import base64
import sys
from pathlib import Path
import yaml

def render(docs, ca):
    deployment = api = 0
    for obj in docs:
        if not obj:
            continue
        name = obj.get("metadata", {}).get("name")
        if obj["kind"] == "Deployment" and name == "metrics-server":
            deployment += 1
            spec = obj["spec"]["template"]["spec"]
            container = next(c for c in spec["containers"] if c["name"] == "metrics-server")
            args = container.setdefault("args", [])
            # Explicitly enable both ends of TLS trust.
            args[:] = [a for a in args if not a.startswith(("--kubelet-insecure-tls", "--kubelet-certificate-authority", "--tls-cert-file", "--tls-private-key-file"))]
            args.extend(["--kubelet-certificate-authority=/var/run/secrets/kubernetes.io/serviceaccount/ca.crt",
                         "--tls-cert-file=/certs/tls.crt", "--tls-private-key-file=/certs/tls.key"])
            spec.setdefault("volumes", []).append({"name":"server-tls","secret":{"secretName":"metrics-server-tls"}})
            container.setdefault("volumeMounts", []).append({"name":"server-tls","mountPath":"/certs","readOnly":True})
        if obj["kind"] == "APIService" and obj["spec"].get("group") == "metrics.k8s.io":
            api += 1
            obj["spec"]["insecureSkipTLSVerify"] = False
            obj["spec"]["caBundle"] = ca
    if deployment != 1 or api < 1:
        raise SystemExit("Pinned Metrics Server manifest layout changed; review it.")
    return docs

if __name__ == "__main__":
    manifest, ca = map(Path, sys.argv[1:])
    docs = list(yaml.safe_load_all(manifest.read_text()))
    print(yaml.safe_dump_all(render(docs, base64.b64encode(ca.read_bytes()).decode()), sort_keys=False))
