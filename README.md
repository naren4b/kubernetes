# Kubernetes on Ubuntu

A minimal, repeatable Kubernetes cluster for labs. One Ubuntu 24.04 machine is enough. No Helm, storage, ingress or applications are installed by default.

## Install

```bash
git clone https://github.com/naren4b/kubernetes.git
cd kubernetes
sudo bash install-kubernetes.sh
```

The script installs containerd, Kubernetes and Calico, and waits for the cluster to be ready. Check it with `kubectl get nodes`.

## Upgrade

```bash
sudo bash upgrade-kubernetes.sh 1.36.9-1.1 --yes
```

Replace the example version with an exact available APT package version. Back up the lab first and verify compatibility. Only a healthy single-node cluster can be upgraded automatically; expect downtime. Same-minor or next-minor upgrades only.

## Manage

```bash
sudo bash manage-kubernetes.sh status
sudo bash manage-kubernetes.sh security
sudo bash manage-kubernetes.sh troubleshoot
sudo bash manage-kubernetes.sh test
```

Use `manage-kubernetes.sh reinstall --yes` to reset and recreate the lab or `manage-kubernetes.sh reset --yes` to destroy local cluster state. These delete cluster state, not the VM. Add sudo as above. Packages, images and some host state remain.

## Before you start

- Dedicated Ubuntu 24.04, sudo, Python 3, working IPv4/DNS and registry/package access.
- Minimum 2 CPUs, 1800 MiB RAM, 10 GiB disk. Prefer 4 CPUs and 8 GiB RAM.
- The API hostname must resolve to the local node IP. All settings are in [lab.conf](lab.conf).
- Infrastructure owns TCP 22 (SSH), 6443 (API) and 80/443 (future apps). The installer does not manage external firewalls or security groups. Restrict SSH and API access to trusted clients.

## More

- [Operations reference](OPERATIONS.md): upgrades, recovery, security, troubleshooting and optional workers.
- [Learning labs and optional add-ons](https://github.com/naren4b/learn/tree/main/kubernetes).
- `make help` lists equivalent shortcuts. `make check` runs offline checks.
- [Official kubeadm documentation](https://kubernetes.io/docs/setup/production-environment/tools/kubeadm/).

Live installation and upgrade validation are still pending.
