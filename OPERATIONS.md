# Operations reference

## Before installation

Run `sudo bash install.sh` on a fresh VM before using Make. It checks root access, the supported Ubuntu release, existing Kubernetes state, host resources, network addresses and CIDR overlap, and installs missing basic tools. It writes a 00-pre-check log; it does not initialize Kubernetes or alter kernel settings. If all prerequisite packages are already installed, it skips APT changes. The prepare stage also ensures the tools for users of the direct Bash installer.

Use a dedicated Ubuntu host with APT and systemd. Ubuntu 26.04 ships containerd 2.x; the installer checks the containerd configuration and CRI readiness. Kubeadm's kernel and system preflight checks remain enabled. If a required kernel module or package is unavailable, investigate the VM image rather than skipping those checks. The installer modifies swap, containerd configuration and kernel settings. It warns about active UFW because it may interfere with Kubernetes and the selected CNI. It does not disable or configure UFW or external firewall rules. Kube-proxy and the selected CNI program their own rules for cluster traffic as designed. Required internal traffic must work; an external port blocked by infrastructure does not itself block installation. Pod and Service CIDRs must not overlap each other or host routes. The API hostname must resolve only to the selected local IPv4 address, except for the documented public IPv4 nip.io option. The installer does not open or flush infrastructure or host firewall rules. Fresh installs use the selected release pin. Reinstall retains the installed patch within the selected minor unless you set an exact matching K8S_PACKAGE_VERSION.

Reset is local: it retains packages, images and possibly local volume data and stale kube-proxy rules. On multi-node clusters, drain and delete workers from the control plane and reset each separately before resetting the control plane. Preserve redacted evidence before reset; restore a clean machine snapshot manually for a pristine baseline.

## EC2 lab integration

The companion [EC2 Terraform lab](https://github.com/naren4b/learn/tree/main/ec2) creates the VM separately, including an Ubuntu 26.04 LTS AMI. Verify the actual OS, accessible CPU and memory, disk, private address and DNS on the VM before installing. Use the VM's resolvable private hostname for the kubeadm API unless a custom DNS name is explicitly configured.

The EC2 lab's default security group allows HTTP/HTTPS and SSH from an approved source, along with traffic within the same security group. Kubernetes API access from outside the security group is not enabled by default. Run kubectl locally over SSH, or arrange trusted external API access and DNS separately through the infrastructure owner. The Kubernetes installer never changes the EC2 security group, AMI, Terraform state or instance lifecycle.

## Resource and network behavior

The installer detects logical CPU count, kernel-visible RAM and free root disk. The documented control-plane floor is 2 CPUs; kubeadm recommends 2 GB or more provisioned RAM per node. Memory and disk warnings are advisory, and upstream kubeadm preflight runs without suppressed errors. No fixed upper limit or predefined resource profile is imposed. Kubernetes still applies normal scheduler, kubelet, eviction and system resource accounting.

Port access is determined by the listener, routing and infrastructure firewall. SSH is provided by the VM. The API uses TLS on the configured port, normally 6443, with authentication and RBAC for protected resources. Application ports 80/443 are reserved for later workloads; no listener, ingress, NodePort or LoadBalancer is created by the base. Keep API access private or limited to trusted addresses. Never expose etcd, kubelet or other internal control-plane ports publicly. Multi-node clusters also require appropriate internal connectivity.

Follow the official [kubeadm installation prerequisites](https://v1-36.docs.kubernetes.io/docs/setup/production-environment/tools/kubeadm/install-kubeadm/), [ports and protocols](https://kubernetes.io/docs/reference/networking/ports-and-protocols/), [release support](https://kubernetes.io/releases/), and [Calico requirements](https://docs.tigera.io/calico/latest/getting-started/kubernetes/requirements). Use documentation matching the installed Kubernetes minor.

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

The installer and security command check representative anonymous RBAC permissions for sensitive API actions. These checks do not cover every resource or network path. The security command inspects metadata only. It does not apply policies, enable audit logging, configure encryption at rest, rotate certificates, or claim CIS compliance. A single-node cluster shares control-plane and workload resources, is not highly available and is not a complete hardened production deployment. The Kubernetes defaults do not automatically provide deny-all application NetworkPolicies, encryption at rest, API audit policy, or protection from every insecure workload. Applying hardening without a plan could break the lab or system workloads. Test security policies in [learn/kubernetes](https://github.com/naren4b/learn/tree/main/kubernetes).

Reference: [Kubernetes security checklist](https://kubernetes.io/docs/concepts/security/security-checklist/).

## Remote API access

For a fresh EC2 lab, pass the actual EC2 public IPv4 address to the bootstrap or set API_SERVER_HOSTNAME to the public nip.io name. A bare IPv4 value is converted to its nip.io hostname. NODE_IP remains the private local interface address. The pre-check permits the public name only when DNS returns its matching routable IPv4 address (or it already resolves to the local node). The control-plane stage creates a managed /etc/hosts entry if needed, before kubeadm init. Kubeadm uses the hostname in controlPlaneEndpoint and certificate SAN, plus the matching IPv4 address as an additional certificate SAN. The API server advertises the private node IP. Reset removes only the exact managed line. Existing conflicting host entries are never overwritten. If the managed line was edited, reset preserves the line and ownership record for manual review. Check the mapping after reboot if your VM image lets cloud-init manage /etc/hosts.

On the local machine, use the actual EC2 public IP, your approved SSH key and a separate kubeconfig:

```bash
umask 077
mkdir -p "$HOME/.kube"
scp -i ~/my-ec2 ubuntu@"$PUBLIC_IP":.kube/config "$HOME/.kube/ec2-lab-$PUBLIC_IP.conf"
export KUBECONFIG="$HOME/.kube/ec2-lab-$PUBLIC_IP.conf"
kubectl cluster-info
kubectl get nodes
kubectl get --raw=/readyz
# Optional: connect directly by the public IPv4 with the same kubeconfig.
kubectl --server="https://$PUBLIC_IP:6443" get nodes
```

The copied kubeconfig grants cluster-admin and contains private client credentials. Do not share or commit it. Remove the local copy when destroying the lab. Never disable TLS verification. The EC2 security group must allow TCP 6443 from your trusted public IP /32. The installer does not change AWS or the firewall. Public IPv4 changes on stop/start invalidate the public hostname; use a new disposable cluster or plan a stable DNS/IP and certificate migration. Workers must resolve the same endpoint hostname to the control plane's private address through their own DNS or host mapping; the installer does not edit worker hosts automatically. Public access depends on nip.io and the client network. Test actual connectivity separately.

## Cilium and Metrics Server

Cilium 1.20.6 is pinned for Kubernetes 1.35 and 1.36. Select Calico explicitly on 1.37 until a compatible Cilium release is reviewed. The CNI is recorded on the control plane and detected for health checks. No in-place CNI migration is supported. Cilium defaults to VXLAN tunneling; multi-node infrastructure must allow UDP 8472 between trusted nodes, not from the internet. Single-node labs do not need external VXLAN access. Cilium reset/reinstall is intentionally refused because kubeadm reset alone does not clean BPF state; restore a clean VM snapshot or provision a fresh VM instead. The upgrade checker validates the target minor but live Cilium upgrades remain untested.

Metrics Server v0.9.2 is pinned. New clusters enable kubelet serving certificate bootstrap. The installer approves only a pending serving CSR with the authenticated local node identity and verified local IP/DNS SANs. For each additional worker, inspect its CSR, signer, subject, usages and SANs against the actual worker identity and addresses before manually approving. Never approve all pending CSRs blindly. Review renewed serving CSRs before expiry. For single-node labs, run `kubectl top nodes` and `kubectl top pods -A`. Both kubelet TLS and aggregated API TLS verification are enabled. No insecure kubelet TLS flag is used.

## Troubleshooting

Installation is split into seven stages in install/. Logs are saved separately in /var/log/kubernetes-lab/ with mode 0600 and directory mode 0700. The worker join stage also writes a private log. Do not publish raw logs; they may contain host-specific details and credential-related errors. Review and redact them before sharing. Logs stay on the VM until it is restored or removed.

```bash
make logs
sudo ls -lt /var/log/kubernetes-lab/
```

After a signing-key download failure, inspect the HTTP status and effective URL in the packages-stage log. The installer uses the official signed Kubernetes APT repository and preserves the previous keyring if download or parsing fails. It does not trust unsigned packages or bypass TLS. A persistent HTTP 403 must be investigated at the repository/CDN or network level. Check Release.key and InRelease for the configured minor before retrying. The official path contains a slash after stable:, for example https://pkgs.k8s.io/core:/stable:/v1.36/deb/Release.key. The key URL and APT source are now derived from the same base URL to prevent a mismatch.

For a failure before kubeadm init, rerun the failed stage then the remaining stages in order using the same lab.conf and overrides. Never rerun control-plane initialization on an existing or partial cluster; inspect and recover it instead. The CNI stage verifies ownership and can be rerun on a ready owned API if the configured pool is unchanged.


Start with `make troubleshoot`. It reports local runtime, kubelet, interfaces, routes, sockets, resource pressure, and API health when reachable. It does not change the host or collect private keys, tokens or kubeconfig contents. Logs and events can still contain sensitive details; inspect locally and redact before sharing.

| Symptom | First check |
| --- | --- |
| API unavailable | kubelet and containerd status, static Pods, port 6443, hostname resolution |
| Node NotReady | Calico node Pods, kubelet logs, CNI files and host routes |
| Calico webhook not ready | Deployment rollout, Pod events and image pulls; do not disable the webhook |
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

CoreDNS and Calico webhooks may remain Pending until a worker joins. Run make test after adding an eligible worker. You can also add workers to an existing single-node cluster; its original scheduling policy is retained.

On the control plane, make join-token prints the exact installed kubeadm package version and a short-lived join command. Copy the token and CA hash privately; do not save them in Git or publish logs. On each manually supplied Ubuntu worker, clone the same repository revision and execute:

```bash
sudo make API_SERVER_HOSTNAME=k8s-api.lab.example \
  K8S_PACKAGE_VERSION=1.36.8-1.1 worker
```

Replace the example package version with the exact version printed by the control plane. Use the same API_SERVER_PORT, POD_CIDR and SERVICE_CIDR on the worker. Enter token and hash at the prompts; no SSH, provisioning or automatic remote execution. The join config is temporary and root-only. Verify nodes on the control plane. This is not a highly available control plane.

Automated upgrade supports only the single-node baseline. Use the official kubeadm multi-node upgrade procedure otherwise.

