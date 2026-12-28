# Kubernetes Lab Factory

Create a small, disposable kubeadm cluster on an existing Ubuntu 24.04 machine, add only what an experiment needs, capture evidence, and reset the Kubernetes state. VM creation, EC2, Terraform, external firewalls and machine termination are out of scope.

## Quick start

The default install creates a single-node Kubernetes cluster where the control plane also runs workloads. Only the Kubernetes runtime, control plane, CoreDNS, kube-proxy and Calico networking are installed. No add-ons are installed automatically.

```bash
git clone https://github.com/naren4b/kubernetes.git
cd kubernetes
make cluster
make status
```

### Infrastructure network access

The infrastructure owner manages security groups, external firewalls and SSH access. The installer does not open or close any ports.

| Access | TCP port | Purpose |
| --- | --- | --- |
| Applications | 80, 443 | Reserved for HTTP and HTTPS experiments |
| VM access | 22 | Existing SSH service |
| Kubernetes API | 6443 | kubectl and authorized API clients |

Restrict SSH and the Kubernetes API to trusted source addresses. Ports 80 and 443 remain available for later experiments; the base install does not start an ingress controller or application listener. The cluster also needs outbound registry and package access. Internal Kubernetes and CNI traffic must work locally; the table is not a host-wide firewall allowlist.

## Layers

```mermaid
flowchart TD
  A[Existing Ubuntu host] --> B[OS preparation]
  B --> C[containerd and Kubernetes packages]
  C --> D{Node role}
  D --> E[Control plane]
  D --> F[Join worker]
  E --> G[Calico]
  F --> G
  G --> H[Optional CLI, storage, Helm and gateway]
  H --> I[Experiment and evidence]
  I --> J[Reset Kubernetes only]
```

## Prerequisites

- Existing dedicated Ubuntu 24.04 machine with systemd, root or sudo, Python 3, working IPv4, DNS and package/image registry access.
- Minimum checks: 2 CPUs, 1800 MiB available total RAM and 10 GiB free root disk. Prefer 4 vCPUs, 8–16 GB RAM and 60 GB disk for add-ons.
- Stable private node IP and resolvable API hostname. Keep SSH and API access restricted to trusted clients.
- Pod and Service CIDRs must not overlap each other or host routes. Each node needs a unique hostname, MAC and product UUID; review the kubeadm networking prerequisites.
- Use a dedicated lab machine: runtime configuration, swap and kernel settings are changed. Active UFW is rejected; review firewall configuration manually. No firewall is opened or flushed automatically.
- Optional entry point: install GNU Make on the existing machine if needed. All scripts also run directly with Bash.

## Configuration

All versions, ports, CIDRs and resource thresholds are declared at the top of [lab.conf](lab.conf). Edit it locally or use environment overrides. The file is trusted Bash configuration; do not store passwords, join tokens or kubeconfigs there.

The default API hostname is the fully qualified hostname. Configure DNS or /etc/hosts yourself so it resolves only to the selected IPv4 control-plane IP. The installer uses that hostname for the API endpoint and certificate SAN, and explicitly sets the kubelet node IP. The remote clients and workers must resolve the same hostname. The node name can also be overridden.

```bash
git clone https://github.com/naren4b/kubernetes.git
cd kubernetes
make help
make cluster
# Or override variables for a dedicated lab:
sudo make NODE_IP=192.168.1.100 API_SERVER_HOSTNAME=k8s-api.lab.example cluster
```

Run ordinary make targets as your login user for defaults; for custom root settings use sudo make VAR=value target, or edit lab.conf. Run make cli without sudo. Direct script entry point: sudo bash bootstrap/cluster.sh install.

The base installs Kubernetes v1.36.x, containerd, Calico and kube-proxy, but no storage provisioner, Helm, cert-manager or ingress. The first build selects the available patch in the configured minor; repeat builds retain the installed patch. Set K8S_PACKAGE_VERSION to the full APT package version for a reproducible patch. Other add-on releases are pinned in lab.conf.

## Optional additional nodes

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

## Optional add-ons

| Target | Purpose |
| --- | --- |
| make cli | Current user's Bash completion and k alias |
| make helm | Pinned Helm 4 binary with published SHA256 checksum |
| make storage | Default local-path StorageClass; refuses another default |
| make ingress | Traefik with traditional Ingress |
| make gateway | Gateway API CRDs and Traefik with both Gateway and Ingress providers |
| make cert-manager | Certificate controller; enables Gateway support if CRDs exist |

```bash
make cli
source ~/.bashrc
make helm
make storage
make gateway
make cert-manager
```

Local-path uses node-local storage and WaitForFirstConsumer; it is not shared or HA. Existing local volume data can survive reset.

### Host ports and Gateway API

Traefik runs as a DaemonSet on the selected node only, with a ClusterIP Service and TCP host ports 80/443. The default is the local control-plane node; use sudo make GATEWAY_NODE=worker-name gateway to select a worker. For a remote selected node manually confirm its ports are free first. The script checks local TCP sockets and scheduled hostPort conflicts; no external firewall or security group is changed. The dashboard is disabled. A lab Gateway permits HTTPRoutes from all namespaces, not a multi-tenant security baseline. On a shared/trusted network restrict access before installing.

The same Helm release is used for either mode. Running make ingress after make gateway disables Gateway routing on that release, so choose deliberately. Gateway mode creates GatewayClass traefik and Gateway traefik-gateway in namespace traefik. HTTP works after an HTTPRoute is attached. Host 443 is reserved but the HTTPS Gateway listener is only created when a TLS Secret is supplied.

Create a Certificate/Secret in the traefik namespace as part of the experiment, then:

```bash
sudo make GATEWAY_TLS_SECRET=lab-tls gateway
kubectl -n traefik get gateway
kubectl get httproute -A
```

A TLS Secret and DNS name are not created automatically; public ACME requires separate domain ownership, routing and firewall access. No public endpoint or issuer is created by default.

## Validation and cleanup

```bash
make status
make test
make restart
make reinstall CONFIRM=yes
make destroy CONFIRM=yes
```

The test creates a uniquely named temporary namespace, checks nodes, CoreDNS and kube-proxy, starts a web and client Pod and tests DNS/HTTP before deleting the namespace. It does not prove cross-node placement, TLS or storage.

Reset and reinstall act only on the local owned lab. Save redacted evidence first. For a multi-node cluster, drain and delete the worker node from the control plane, then run make destroy CONFIRM=yes on that worker. Repeat on all workers before resetting the control plane. If the API is broken, reset each owned node individually. Reinstall resets and recreates the base only; re-run requested add-ons. No VM termination, package purge, host-wide firewall flush or secure erasure. The original kubeconfig is removed only on checksum match; an unrelated or modified kubeconfig is retained. Legacy owner markers are supported. Calico state and interfaces are cleaned, but stale kube-proxy rules and local-path files can remain. Restore a clean machine snapshot manually if a pristine network baseline is required.

## Compatibility

The original [install-kubernetes.sh](labs/00-cluster-bootstrap/install-kubernetes.sh) remains an entry point for the same minimal base. Install and reinstall no longer add local-path automatically; use make storage only when needed. The original [setup-cli-tools.sh](labs/00-cluster-bootstrap/setup-cli-tools.sh) configures completion and installs Helm. Both now require the complete repository checkout, not just a standalone downloaded file. Use make cluster for the new minimal base. See [bootstrap exercise](labs/00-cluster-bootstrap/README.md), [learning plan](LEARNING-PLAN.md) and [checkpoint](CHECKPOINT.md).

## Sources

- https://v1-36.docs.kubernetes.io/docs/setup/production-environment/tools/kubeadm/install-kubeadm/
- https://v1-36.docs.kubernetes.io/docs/setup/production-environment/tools/kubeadm/create-cluster-kubeadm/
- https://kubernetes.io/docs/tasks/administer-cluster/kubeadm/adding-linux-nodes/
- https://docs.tigera.io/calico/latest/getting-started/kubernetes/self-managed-onprem/config-options
- https://github.com/traefik/traefik-helm-chart/tree/v43.4.0/traefik
- https://github.com/helm/helm/releases/tag/v4.3.3
- https://cert-manager.io/v1.20-docs/installation/helm/
- https://cert-manager.io/docs/configuration/acme/http01/

## Verification

Run make check for offline Bash syntax, configuration defaults and overrides, Make target dry runs, legacy wrapper dispatch and destructive confirmation checks. The Traefik modes were checked against the pinned chart values schema during development. No chart rendering or new live install, worker join, gateway traffic, storage or reset test has been performed.
