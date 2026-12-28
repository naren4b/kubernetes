# Lab 00: Bootstrap and inspect

Use the [layered lab framework](../../README.md) from an existing dedicated Ubuntu machine. Run make cluster from the kubernetes directory for the minimal base; install optional components on demand. The legacy installer wrapper also installs only the minimal base. SSH and external access rules are infrastructure prerequisites; HTTP and HTTPS ports are reserved for later experiments.

Collect redacted evidence after installation:

```bash
kubectl get nodes -o wide
kubectl get pods -A -o wide
kubectl get svc -A
kubectl cluster-info
sudo ls -l /etc/kubernetes/manifests/
sudo ls -l /etc/kubernetes/pki/
sudo kubeadm certs check-expiration
sudo crictl ps
ip addr
ip route
ip link
sudo iptables-save
sudo nft list ruleset
sudo cat /etc/containerd/config.toml
sudo ls -l /etc/cni/net.d/
sudo ls -l /opt/cni/bin/
```

Do not print private keys, kubeconfigs or join tokens.

## Validation

From the kubernetes directory, make status and make test verify node readiness, API, CoreDNS and basic Service traffic. Also inspect control-plane static Pods, kube-proxy, Calico and certificates. Record actual versions and results in the checkpoint.

Questions: Why are control-plane components static Pods? Why is the node NotReady before CNI setup? What is the difference between Pod and Service CIDRs?

For failures collect redacted journalctl -u kubelet and journalctl -u containerd logs. Use make restart after fixes. For a fresh lab, use make reinstall CONFIRM=yes; save evidence before destroying state. Use make storage or make gateway only if the experiment requires them. For a pristine networking baseline restore a machine snapshot manually.
