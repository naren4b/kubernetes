# Upgrade an owned single-node cluster

The upgrade is in place, not a reinstall. It uses kubeadm and the Kubernetes APT repository. Expect downtime because there is only one node.

## Before running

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

## Sequence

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

## Failed upgrade

Stop and inspect `make troubleshoot`, `kubeadm version`, `kubectl version`, the node version, and installed APT packages. The script deliberately does not force a rollback, ignore preflight errors, reset the cluster, or automatically uncordon on failure. A partial upgrade may require manual recovery before this script can be rerun. Follow the official upgrade and recovery instructions for the exact point of failure. Kubeadm can leave etcd and manifest backups in /etc/kubernetes/tmp; protect these files. Restore your independent backup if recovery requires it. Do not copy backups into Git.

For reinstall after a minor upgrade, set K8S_MINOR to the upgraded minor. If changing the selected minor, review the package version and Calico compatibility first.

Sources: [kubeadm upgrade](https://kubernetes.io/docs/tasks/administer-cluster/kubeadm/kubeadm-upgrade/), [version skew policy](https://kubernetes.io/releases/version-skew-policy/), [Calico system requirements](https://docs.tigera.io/calico/latest/getting-started/kubernetes/requirements).
