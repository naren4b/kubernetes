# Security baseline and inspection

```bash
make security
sudo kubeadm certs check-expiration
kubectl auth can-i --list
kubectl get networkpolicies -A
```

The installer uses the signed Kubernetes APT repository, kubeadm-managed TLS, an API hostname in the certificate, and a root-only ownership marker. The admin kubeconfig is copied with mode 0600. Treat it as a privileged credential.

Review the results:
- Expose only trusted access to SSH and the API. Keep etcd, kubelet and control-plane endpoints off public networks.
- Check certificate expiry, PKI permissions and admin kubeconfig access.
- Review ClusterRoleBindings and use least-privilege RBAC for experiments.
- Review namespace Pod Security Admission labels and NetworkPolicies. An empty policy list does not provide network isolation.
- Review audit logging, encryption at rest, workload security contexts and image provenance separately before production use.

The security command inspects metadata only. It does not apply policies, enable audit logging, configure encryption at rest, rotate certificates, or claim CIS compliance. Applying hardening without a plan could break the lab or system workloads. Test security policies in [learn/kubernetes](https://github.com/naren4b/learn/tree/main/kubernetes).

Reference: [Kubernetes security checklist](https://kubernetes.io/docs/concepts/security/security-checklist/).
