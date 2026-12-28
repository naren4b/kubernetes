# Operations reference

## Before installation

Use a dedicated Ubuntu host. The installer modifies swap, containerd configuration and kernel settings. It refuses an active UFW firewall; review networking manually. Pod and Service CIDRs must not overlap each other or host routes. The API hostname must resolve only to the selected local IPv4 address. No firewall rules are opened or flushed. Reinstall retains the installed patch within the selected minor unless you set an exact matching K8S_PACKAGE_VERSION.

Reset is local: it retains packages, images and possibly local volume data and stale kube-proxy rules. On multi-node clusters, drain and delete workers from the control plane and reset each separately before resetting the control plane. Preserve redacted evidence before reset; restore a clean machine snapshot manually for a pristine baseline.

## Reset and restore

Before installation, use your VM platform to capture a clean Ubuntu snapshot (or record the original VM image). Keep it separate from the experiment and protect it as infrastructure data. Save any evidence outside the VM before restoring it.

- `make reset CONFIRM=yes` (or `sudo bash manage-kubernetes.sh reset --yes`) removes owned local Kubernetes state. It does not remove every installed package, image, host setting, firewall rule or persistent volume.
- `make reinstall CONFIRM=yes` resets and recreates Kubernetes on the same VM; it does not restore the OS to its starting point.
- To return to the exact pre-install VM state, restore the clean snapshot through the infrastructure owner, including any relevant disks. If there is no snapshot, recreate from the original VM image. Verify the resulting hostname, IP, SSH access and expected storage state before installing again.

VM rollback is platform-specific and not performed by these scripts. Never assume an existing cluster reset is equivalent to a VM rollback.

## Upgrade an owned single-node cluster

The upgrade is in place, not a reinstall. It uses kubeadm and the Kubernetes APT repository. Expect downtime because there is only one node.

### Before running

- Take an infrastructure snapshot or tested etcd/configuration backup and separate backups of persistent workload data. The script does not take a VM snapshot. Kubeadm's local backups are not a substitute for independent backups.
- Check the current and target Kubernetes release notes, available APT package versions, Calico's supported Kubernetes matrix, containerd compatibility and installed workload/API compatibility. Calico and optional add-ons are not upgraded automatically.
- Verify a healthy owned single-node control plane with local stacked etcd. All Kubernetes packages and the running API and kubelet must match. Resolve partial upgrades first.
- Expect workload evictions. Remove or resolve blockers such as PodDisruptionBudgets, unmanaged Pods and emptyDir volumes before upgrading. The script does not force eviction or delete emptyDir data.

Use the target minor repository in the official [upgrade guide](https://kubernetes.io/docs/tasks/administer-cluster/kubeadm/kubeadm-upgrade/) to identify the exact package version. The script switches the configured Kubernetes APT source to the target minor and checks all three packages exist. It does not modify other APT sources.

```bash
make status
make test
sudo bash upgrade-kubernetes.sh 1.36.9-1.1 --yes
make test
```

Example version only. The confirmation means that you have taken backups, checked compatibility and accept disruption. Upgrades to the same patch, older versions, skipped minors and pre-release versions are rejected.

### Sequence

```mermaid
flowchart TD
  A[Check backup and compatibility manually] --> B[Health, version and drain checks]
  B --> C[Install target kubeadm]
  C --> D[kubeadm upgrade plan and apply]
  D --> E[Drain node]
  E --> F[Upgrade kubelet and kubectl]
  F --> G[Restart kubelet and verify version]
  G --> H[Uncordon and verify core components]
```

Kubeadm renews its managed certificates by default. A user kubeconfig copied by this installer is refreshed only if its recorded checksum still matches. Other kubeconfigs need manual review.

### Failed upgrade

Stop and inspect `make troubleshoot`, `kubeadm version`, `kubectl version`, the node version, and installed APT packages. The script deliberately does not force a rollback, ignore preflight errors, reset the cluster, or automatically uncordon on failure. A partial upgrade may require manual recovery before this script can be rerun. Follow the official upgrade and recovery instructions for the exact point of failure. Kubeadm can leave etcd and manifest backups in /etc/kubernetes/tmp; protect these files. Restore your independent backup if recovery requires it. Do not copy backups into Git.

For reinstall after a minor upgrade, set K8S_MINOR to the upgraded minor. If changing the selected minor, review the package version and Calico compatibility first.

Sources: [kubeadm upgrade](https://kubernetes.io/docs/tasks/administer-cluster/kubeadm/kubeadm-upgrade/), [version skew policy](https://kubernetes.io/releases/version-skew-policy/), [Calico system requirements](https://docs.tigera.io/calico/latest/getting-started/kubernetes/requirements).

## Security baseline and inspection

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

## Troubleshooting

Start with `make troubleshoot`. It reports local runtime, kubelet, interfaces, routes, sockets, resource pressure, and API health when reachable. It does not change the host or collect private keys, tokens or kubeconfig contents. Logs and events can still contain sensitive details; inspect locally and redact before sharing.

| Symptom | First check |
| --- | --- |
| API unavailable | kubelet and containerd status, static Pods, port 6443, hostname resolution |
| Node NotReady | Calico node Pods, kubelet logs, CNI files and host routes |
| DNS fails | CoreDNS rollout, Service and EndpointSlice state |
| Service traffic fails | kube-proxy, Calico and host networking |
| Certificate error | API hostname and kubeadm certificate expiry |
| Upgrade stops | package versions, node cordon status and kubeadm output |

```bash
sudo journalctl -u kubelet -u containerd -n 100 --no-pager
sudo crictl ps -a
kubectl get pods -A -o wide
kubectl get events -A --sort-by=.lastTimestamp
kubectl get svc,endpointslices -A
```

Fix the cause before `make restart`. Use `make reinstall CONFIRM=yes` only when ready to lose cluster state. Do not reset an upgrade failure as a first response; see [upgrade recovery](#failed-upgrade).

## Optional worker installation

Single-node is default: the control-plane taint is removed so workloads can run there. For a new dedicated control plane that should not run ordinary workloads, use:

```bash
sudo make CLUSTER_MODE=multi-node cluster
make join-token
```

CoreDNS may remain Pending until a worker joins. You can also add workers to an existing single-node cluster; its original scheduling policy is retained.

On the control plane, make join-token prints the exact installed kubeadm package version and a short-lived join command. Copy the token and CA hash privately; do not save them in Git or publish logs. On each manually supplied Ubuntu worker, clone the same repository revision and execute:

```bash
sudo make API_SERVER_HOSTNAME=k8s-api.lab.example \
  K8S_PACKAGE_VERSION=1.36.8-1.1 worker
```

Replace the example package version with the exact version printed by the control plane. Use the same API_SERVER_PORT, POD_CIDR and SERVICE_CIDR on the worker. Enter token and hash at the prompts; no SSH, provisioning or automatic remote execution. The join config is temporary and root-only. Verify nodes on the control plane. This is not a highly available control plane.

Automated upgrade supports only the single-node baseline. Use the official kubeadm multi-node upgrade procedure otherwise.

