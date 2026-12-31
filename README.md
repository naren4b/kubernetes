# Kubernetes lab on Ubuntu

Designed for a **fresh Ubuntu VM**. Install a standard kubeadm single-node Kubernetes cluster using the upstream production-environment setup guide, run an experiment, and discard the VM through your infrastructure tools. No VM provisioning or termination is included. For repeatable VM restoration, take a clean pre-install snapshot using your infrastructure tools.

## Kubernetes versions

| Branch | Pinned Kubernetes version |
| --- | --- |
| main / v1.36 | v1.36.8 (default) |
| v1.35 | v1.35.12 |
| v1.37 | v1.37.4 |

The pins match the selected upstream patch releases on 2026-12-28. The v1.37 branch tracks the latest reviewed patch in that minor, not the latest global Kubernetes release. Calico v3.33 supports these three minors. Cilium 1.20.6 is the default for the tested v1.35/v1.36 lines; select Calico explicitly for v1.37. Revisit the pins when upstream security patches are published. Use an exact patch when reproducibility matters.

Select a branch with `git clone --branch v1.37 https://github.com/naren4b/kubernetes.git` or use `bash bootstrap.sh v1.37`. The default clone is main. An explicit `K8S_PACKAGE_VERSION` overrides the default pin within the selected minor. An already installed patch is retained on reinstall; use the upgrade command for version changes.

Official references: [Kubernetes releases](https://kubernetes.io/releases/), [Calico requirements](https://docs.tigera.io/calico/latest/getting-started/kubernetes/requirements).

## Quick start

On a fresh Ubuntu VM, download and inspect the bootstrap script from the reviewed main branch, then run it as your intended login user:

```bash
wget -O bootstrap.sh https://raw.githubusercontent.com/naren4b/kubernetes/main/bootstrap.sh
bash bootstrap.sh
source ~/.bashrc
```

The interactive bootstrap asks for the Kubernetes API endpoint. Enter the EC2 public IPv4 address, its hostname, or an HTTPS URL on port 6443. Press Enter to use the VM hostname (`hostname`). An explicit endpoint skips the prompt, for example `bash bootstrap.sh v1.36 api.example.com`. Non-interactive runs without an endpoint use the VM hostname. The script clones into ~/kubernetes, installs any missing Git and prerequisite tools, then runs make install. It refuses an existing checkout instead of overwriting it. Review the script before running it with sudo privileges. All existing installation stage logs are retained.

To publish a Gist, copy the complete bootstrap.sh file, including its shebang. Keep only this entrypoint in the Gist; the installation logic and settings stay in this repository. Use the Gist's raw URL with wget, and run as the intended login user.

### Remote EC2 administration

Pass the instance's public IPv4 address (or its matching nip.io hostname) to the bootstrap. The public IP is an input, not the node IP:

```bash
bash bootstrap.sh v1.36 "$PUBLIC_IP"
# Equivalent: bash bootstrap.sh v1.36 "$PUBLIC_IP.nip.io"
```

The installer uses the private node IP for kubeadm and the nip.io hostname in the kubeconfig. The API certificate also includes the public IPv4 address for direct IP access. On the control plane, it adds one managed /etc/hosts entry only when public DNS resolves to the embedded public IP; the local API path then uses the private IP. Reset removes the exact lab-owned entry and preserves unrelated host mappings. The infrastructure owner must allow TCP 6443 only from trusted administrator sources. See [OPERATIONS.md](OPERATIONS.md#remote-api-access) for local access and limitations.

To install manually:


```bash
git clone https://github.com/naren4b/kubernetes.git
cd kubernetes
sudo bash install.sh
sudo make install
source ~/.bashrc
kubectl get nodes
```

The standalone `install.sh` checks the VM and installs missing prerequisite tools, including Make, Python, curl and GPG. It does not initialize Kubernetes or change kernel settings. You can also use `sudo bash install-kubernetes.sh`, which ensures the prerequisites during the prepare stage.

The installer sets up containerd, Kubernetes, Cilium (default) or Calico, and Metrics Server. In single-node mode it waits for the node, control-plane Pods and core networking workloads, including the selected CNI and both default CoreDNS replicas. It also checks representative anonymous API permissions. A pinned temporary Helm binary installs Cilium; no persistent Helm CLI, storage, ingress or applications are installed. It refuses existing or partial clusters instead of silently resetting them.

## Post-installation: connect from your local machine

Run these commands on your local Linux, macOS or WSL machine, not on EC2. Install `kubectl` locally first. Use the same public IPv4 entered during bootstrap and the SSH private key used to access the EC2 instance. The security group must allow SSH (22) and Kubernetes API (6443) from your trusted IP.

```bash
PUBLIC_IP="<EC2-public-IP>"
SSH_KEY="$HOME/my-ec2"
KUBE_FILE="$HOME/.kube/ec2-lab-$PUBLIC_IP.conf"

umask 077
mkdir -p "$HOME/.kube"
scp -i "$SSH_KEY" ubuntu@"$PUBLIC_IP":.kube/config "$KUBE_FILE"
chmod 600 "$KUBE_FILE"
export KUBECONFIG="$KUBE_FILE"

kubectl cluster-info
kubectl get nodes
kubectl get pods -A
kubectl top nodes
kubectl top pods -A
```

The copied kubeconfig uses the public API hostname configured at installation. If you entered the public IPv4, you can also test direct IP access with:

```bash
kubectl --server="https://$PUBLIC_IP:6443" get nodes
```

The kubeconfig grants cluster-admin access. Keep it private, never commit it, and remove it when the lab is destroyed. This uses a separate file instead of overwriting your default kubeconfig. Do not disable TLS verification. See [OPERATIONS.md](OPERATIONS.md#remote-api-access) for details.

## Select networking

For production networking design, IP planning, CNI trade-offs and scaling, see the [Kubernetes networking reference](https://github.com/naren4b/self-hosted-kubernetes/tree/main/docs/kubernetes-networking).

The interactive bootstrap asks for the CNI (default Cilium). For unattended setup:

```bash
CNI=cilium bash bootstrap.sh v1.36
CNI=calico bash bootstrap.sh v1.37
```

Both modes retain kube-proxy. Cilium uses Kubernetes PodCIDRs and enables local Hubble flow observability; Relay and UI remain optional. Existing clusters retain their installed CNI. Switch providers only on a fresh VM. Cilium reset/reinstall is intentionally blocked until host BPF cleanup is independently validated.

Metrics Server is installed by default with trusted kubelet serving certificates and APIService TLS verification. Run `kubectl top nodes` and `kubectl top pods -A`. For workers, review and approve serving CSRs manually (see [OPERATIONS.md](OPERATIONS.md)).

## Installation stages and logs

Run the pre-check first on a fresh VM. Then `make install` runs the seven numbered stages in order:

| Target | Script |
| --- | --- |
| sudo bash install.sh (or make prereq) | install.sh (host and tools only) |
| make prepare | install/01-prepare-os.sh |
| make runtime | install/02-containerd.sh |
| make packages | install/03-kubernetes-packages.sh |
| make control-plane | install/04-control-plane.sh |
| make cni | install/05-cni.sh (dispatches Cilium or Calico) |
| make cli | install/06-cli.sh |
| make metrics | install/07-metrics-server.sh |

Each stage writes its own timestamped root-only log in /var/log/kubernetes-lab/ and stops on failure. Run `make logs` to list them. For a failed package download, fix repository connectivity, then run `make packages`, `make control-plane`, `make cni` and `make cli` in order if the control plane has not yet been initialized. Use the same configuration and sudo login user across stages.

Run installation with sudo from your intended login account. If you install directly from a root shell, use `make install LAB_USER=ubuntu` to explicitly select the administrator account. The installer creates its private kubeconfig for that account only. The CLI stage adds Bash completion and the `k` alias once; reload your shell with `source ~/.bashrc`. On an existing cluster, run `make cli` to configure the current sudo login user without reinstalling.

Review and redact the failed stage log before sharing it with the advisor. No raw logs or credentials go into Git.

## Prerequisites

- Dedicated Ubuntu VM with APT and systemd, sudo, Python 3 and working DNS and package/image registry access.
- Follow kubeadm requirements: at least 2 CPUs on a control-plane VM and 2 GB RAM per node. No fixed maximum CPU, RAM or disk capacity. Available resources are detected; the disk check is advisory. Kubeadm preflight remains authoritative.
- The API hostname must resolve to the selected local IPv4 address, or use the public IPv4 nip.io option described below. Defaults and overrides are in [lab.conf](lab.conf).
- Infrastructure controls TCP 22 (SSH), 6443 (API) and 80/443 (future applications). A port is externally reachable only if a service is listening and the network permits access. No default HTTP/HTTPS listener is installed. Restrict SSH and API access to trusted sources; never expose etcd or kubelet publicly. Required internal Kubernetes and CNI traffic must still work.

Kubeadm defaults provide the baseline TLS and RBAC controls. Single-node scheduling is intentional; this is not an HA cluster or a fully hardened production service. Review the [Kubernetes security checklist](https://kubernetes.io/docs/concepts/security/security-checklist/) before production use.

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

Follow the [version-specific kubeadm documentation](https://v1-36.docs.kubernetes.io/docs/setup/production-environment/tools/kubeadm/) for the configured default. For overrides, check the Kubernetes release support and Calico compatibility before changing versions.

Ubuntu 24.04 and 26.04 were previously reviewed. Other Ubuntu releases are accepted by detection, not certified. Required packages, a Python TOML parser, CRI, kernel modules and kubeadm preflight must work. Live validation of every release/OS combination remains pending.
