# Kubernetes lab on Ubuntu

Designed for a **fresh Ubuntu 24.04 VM**. Install a working single-node Kubernetes cluster, run an experiment, and discard the VM through your infrastructure tools. No VM provisioning or termination is included. For repeatable VM restoration, take a clean pre-install snapshot using your infrastructure tools.

## Quick start

```bash
git clone https://github.com/naren4b/kubernetes.git
cd kubernetes
sudo bash install-kubernetes.sh
kubectl get nodes
```

The installer sets up containerd, Kubernetes and Calico. It waits for the node and core networking components to be ready. No Helm, storage, ingress or applications are installed. It refuses existing or partial clusters instead of silently resetting them.

## Prerequisites

- Dedicated Ubuntu 24.04 VM, sudo, Python 3 and working DNS and package/image registry access.
- Minimum 2 CPUs, 1800 MiB RAM, 10 GiB free disk. Prefer 4 CPUs and 8 GiB RAM.
- The API hostname must resolve to the selected local IPv4 address. Defaults and overrides are in [lab.conf](lab.conf).
- Infrastructure controls TCP 22 (SSH), 6443 (API) and 80/443 (future applications). Restrict SSH and API access to trusted sources. No default HTTP/HTTPS listener is installed.

## Optional operations

| Need | Command |
| --- | --- |
| Health | `sudo bash manage-kubernetes.sh status` |
| Troubleshooting | `sudo bash manage-kubernetes.sh troubleshoot` |
| Security inspection | `sudo bash manage-kubernetes.sh security` |
| DNS and Service test | `sudo bash manage-kubernetes.sh test` |
| Reset Kubernetes only | `make reset CONFIRM=yes` |
| Reuse the same VM | `sudo bash manage-kubernetes.sh reinstall --yes` |
| Upgrade in place | `sudo bash upgrade-kubernetes.sh 1.36.9-1.1 --yes` |

Reset and reinstall destroy local cluster state, not all changes to Ubuntu. To return the VM to its original state, restore the pre-install snapshot (or recreate the VM from its original image) outside this repository. The upgrade version is an example; use an exact available version, take backups and review compatibility before upgrading. Neither operation is needed for a new VM.

See [OPERATIONS.md](OPERATIONS.md) for reset, upgrade, recovery and optional worker nodes. `make help` lists equivalent shortcuts; `make check` runs offline checks. Application and add-on experiments belong in [learn/kubernetes](https://github.com/naren4b/learn/tree/main/kubernetes).

## AI advisor

[AGENTS.md](AGENTS.md) defines the Kubernetes Lab Advisor for a coding agent working in this repository. Ask it to plan, inspect, troubleshoot or advise on any experiment. No autonomous service is installed.

Live installation and upgrade verification remain pending.
