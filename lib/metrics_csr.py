#!/usr/bin/env python3
"""Return pending kubelet-serving CSR names for the verified local node only."""
import base64
import ipaddress
import json
import sys
from cryptography import x509
from cryptography.x509.oid import NameOID

def eligible(item, node, ip, dns_names):
    spec = item["spec"]
    status = item.get("status", {})
    if (spec.get("signerName") != "kubernetes.io/kubelet-serving"
            or spec.get("username") != "system:node:" + node
            or "system:nodes" not in spec.get("groups", [])
            or status.get("certificate") or status.get("conditions")):
        return False
    usages = set(spec.get("usages", []))
    if usages not in ({"digital signature", "server auth"},
                      {"digital signature", "key encipherment", "server auth"}):
        return False
    try:
        csr = x509.load_pem_x509_csr(base64.b64decode(spec["request"], validate=True))
        if not csr.is_signature_valid or csr.subject != x509.Name([
            x509.NameAttribute(NameOID.ORGANIZATION_NAME, "system:nodes"),
            x509.NameAttribute(NameOID.COMMON_NAME, "system:node:" + node),
        ]):
            # Subject RDN ordering may vary; accept exactly the expected two attributes.
            attrs = sorted((a.oid.dotted_string, a.value) for a in csr.subject)
            expected = sorted([(NameOID.ORGANIZATION_NAME.dotted_string, "system:nodes"),
                               (NameOID.COMMON_NAME.dotted_string, "system:node:" + node)])
            if not csr.is_signature_valid or attrs != expected:
                return False
        san = csr.extensions.get_extension_for_class(x509.SubjectAlternativeName).value
        # No URI, email or other SAN types. All IP SANs must be the node's local IP.
        if any(not isinstance(name, (x509.IPAddress, x509.DNSName)) for name in san):
            return False
        ips = set(san.get_values_for_type(x509.IPAddress))
        names = set(san.get_values_for_type(x509.DNSName))
        return ips == {ipaddress.ip_address(ip)} and names <= set(dns_names)
    except (ValueError, KeyError, x509.ExtensionNotFound):
        return False

if __name__ == "__main__":
    node, ip, *names = sys.argv[1:]
    for item in json.load(sys.stdin)["items"]:
        if eligible(item, node, ip, [node, *names]):
            print(item["metadata"]["name"])
