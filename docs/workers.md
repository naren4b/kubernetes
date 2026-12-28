# Optional worker installation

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
