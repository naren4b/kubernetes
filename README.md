# Kubernetes lifecycle

Install, upgrade, inspect, troubleshoot and reset native Kubernetes on an existing Ubuntu 24.04 machine. The default is one node running both the control plane and workloads.

```mermaid
flowchart TD
  A[Existing Ubuntu] --> B[Install Kubernetes]
  B --> C[Ready single-node cluster]
  C --> D[Security and troubleshooting]
  C --> E[Upgrade in place]
  E --> C
  C --> F[Reset or reinstall]
  C --> G[Optional experiments in learn/kubernetes]
```

## Prerequisites

- Dedicated Ubuntu 24.04 machine, systemd, root or sudo, Python 3, IPv4, DNS, package and image registry access.
- Minimum 2 CPUs, 1800 MiB RAM and 10 GiB free root disk. Prefer 4 CPUs and 8 GiB RAM.
- Stable local IPv4 address and API hostname resolving to that address. Pod and Service CIDRs must not overlap the host routes or each other.
- Infrastructure owner manages external firewalls, security groups and SSH. The script does not open or close ports. Active UFW is rejected; review host networking manually.

| External access | TCP ports |
| --- | --- |
| SSH | 22 |
| Applications | 80, 443 |
| Kubernetes API | 6443 |

Restrict SSH and API access to trusted sources. HTTP and HTTPS stay free for future workloads. This is not a host firewall allowlist; internal Kubernetes and CNI traffic must work locally. No VM creation, termination or paid infrastructure is in scope.

## Install

```bash
git clone https://github.com/naren4b/kubernetes.git
cd kubernetes
sudo bash install-kubernetes.sh
```

Or use `make install` (requires GNU Make). Configuration and overrides are in [lab.conf](lab.conf), including the Kubernetes minor (default v1.36), exact package version, node IP, hostname, Calico version and CIDRs. The default API endpoint uses the fully qualified hostname. Configure DNS or /etc/hosts yourself so the hostname resolves to the selected local IPv4 address. Example:

```bash
sudo NODE_IP=192.168.1.100 API_SERVER_HOSTNAME=k8s-api.lab.example bash install-kubernetes.sh
```

The installer configures containerd, kubeadm, kubelet, kubectl, CoreDNS, kube-proxy and Calico. It waits for node and system components to be ready. No Helm, storage provisioner, ingress, Gateway API, cert-manager or application is installed. A first install chooses an available patch version; reinstall retains the installed patch within the selected minor. Use K8S_PACKAGE_VERSION to pin it.

## Upgrade

One command, in place:

```bash
sudo bash upgrade-kubernetes.sh 1.36.9-1.1 --yes
# Or:
make upgrade UPGRADE_PACKAGE_VERSION=1.36.9-1.1 CONFIRM=yes
```

The version above is an example, not a promise of package availability. Supply an exact available package version, within the same minor or the next minor. Read [upgrade prerequisites and recovery](docs/upgrade.md) first. Back up the machine and workload data, check Calico compatibility and expect downtime. Only a healthy owned single-node control plane is supported by automated upgrade. No downgrade, minor skipping or automatic rollback.

## Operations

| Target | Purpose |
| --- | --- |
| make status | API and node health |
| make test | DNS and Service smoke test (temporary namespace) |
| make security | Read-only security inspection |
| make troubleshoot | Local and API diagnostics |
| make restart | Restart containerd and kubelet |
| make reinstall CONFIRM=yes | Reset and recreate the base |
| make destroy CONFIRM=yes | Reset local cluster state only |
| make check | Offline checks |

Read [security](docs/security.md) and [troubleshooting](docs/troubleshooting.md). After a minor upgrade, use the new K8S_MINOR for reinstall. Save redacted evidence before reset. Reset retains packages, images, host settings and possible local volume data. It does not flush host-wide firewall rules; stale kube-proxy rules may remain. Restore a clean VM snapshot manually for a pristine baseline.

[Optional worker installation](docs/workers.md) remains available for multi-node experiments. Automated multi-node upgrade is not supported.

## Learning labs

Learning plans, checkpoints, CLI tools, Helm, local storage, Traefik, Gateway API and certificate experiments belong in [learn/kubernetes](https://github.com/naren4b/learn/tree/main/kubernetes). Install them separately when needed.

## Verification

Run make check for offline syntax, configuration, target dry runs, upgrade-version and confirmation checks. No new live install, upgrade, worker join or reset was run during this change.

## References

- [Install kubeadm](https://kubernetes.io/docs/setup/production-environment/tools/kubeadm/install-kubeadm/)
- [Create a cluster](https://kubernetes.io/docs/setup/production-environment/tools/kubeadm/create-cluster-kubeadm/)
- [Upgrade kubeadm clusters](https://kubernetes.io/docs/tasks/administer-cluster/kubeadm/kubeadm-upgrade/)
- [Calico requirements](https://docs.tigera.io/calico/latest/getting-started/kubernetes/requirements)
