#!/usr/bin/env python3
"""Offline certificate and manifest checks."""
import base64
import ipaddress
import sys
from pathlib import Path
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.x509.oid import NameOID
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "lib"))
from metrics_csr import eligible
from metrics_manifest import render

node, ip = "lab-node", "192.0.2.10"
key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
def fixture(addr, name):
    csr = x509.CertificateSigningRequestBuilder().subject_name(x509.Name([
        x509.NameAttribute(NameOID.ORGANIZATION_NAME, "system:nodes"),
        x509.NameAttribute(NameOID.COMMON_NAME, "system:node:" + node),
    ])).add_extension(x509.SubjectAlternativeName([
        x509.IPAddress(ipaddress.ip_address(addr)), x509.DNSName(name)
    ]), critical=False).sign(key, hashes.SHA256())
    return {"spec":{"signerName":"kubernetes.io/kubelet-serving","username":"system:node:"+node,
                    "groups":["system:nodes"],"usages":["digital signature","key encipherment","server auth"],
                    "request":base64.b64encode(csr.public_bytes(serialization.Encoding.PEM)).decode()}}
assert eligible(fixture(ip,node), node,ip,[node])
assert not eligible(fixture("192.0.2.11",node),node,ip,[node])
assert not eligible(fixture(ip,"other"),node,ip,[node])
bad = fixture(ip,node)
bad["spec"]["username"] = "system:node:other"
assert not eligible(bad,node,ip,[node])
bad = fixture(ip,node)
bad["status"] = {"conditions":[{"type":"Approved"}]}
assert not eligible(bad,node,ip,[node])
docs = [{"kind":"Deployment","metadata":{"name":"metrics-server"},"spec":{"template":{"spec":{"containers":[{"name":"metrics-server","args":["--kubelet-insecure-tls"]}]}}}},
        {"kind":"APIService","spec":{"group":"metrics.k8s.io","insecureSkipTLSVerify":True}}]
out=render(docs,"Y2E=")
args=out[0]["spec"]["template"]["spec"]["containers"][0]["args"]
assert "--kubelet-insecure-tls" not in args
assert "--kubelet-certificate-authority=/var/run/secrets/kubernetes.io/serviceaccount/ca.crt" in args
assert out[1]["spec"]["insecureSkipTLSVerify"] is False and out[1]["spec"]["caBundle"] == "Y2E="
print("Metrics Server CSR and TLS manifest tests passed.")
