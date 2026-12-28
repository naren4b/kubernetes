# Learning checkpoint

Date: 2026-12-12

Current milestone: Lab 00, cluster bootstrap.

- [ ] Ubuntu machine ready
- [ ] Execute installation script
- [ ] Verify node is Ready
- [ ] Verify system Pods are running
- [ ] Collect control-plane information
- [ ] Collect Linux networking information

Repeatable lifecycle script prepared. No live installation evidence or infrastructure provisioning. Do not advance until the baseline is verified.

## Repeatability validation (pending)

- [ ] First install succeeds
- [ ] Restart retains workloads
- [ ] Reset requires explicit confirmation
- [ ] Reinstall creates a new cluster on the same VM
- [ ] API hostname and TLS remain valid
- [ ] Inspect remaining host network rules after reset

## Bootstrap attempt, 2026-12-12

User output from a dedicated lab VM confirms Ubuntu preparation, kernel sysctl configuration, containerd configuration and Kubernetes v1.36 APT repository retrieval. Installation stopped at line 171, the apt-cache policy pipeline. kubectl was not installed; kubeadm init was not reached. Likely cause: awk exits early and apt-cache receives SIGPIPE under pipefail. Updated pipeline to consume all input; retry install without reset. Fix not yet validated on the VM.

## Bootstrap retry

User output confirms kubeadm, kubelet and kubectl installed and held. Script stopped at crictl: command not found before kubeadm init. Explicitly install cri-tools and check crictl availability. Retry install without reset. VM verification pending.

## Bootstrap update

Owner reports cluster installed. Live node and Pod outputs have not yet been supplied. Added default local-path storage to install/reinstall and standalone storage mode. Validate provisioner readiness and PVC binding with a consumer Pod before closing the checkpoint.

## Layered lab framework | 2026-12-28

Owner clarified the objective: create a standard disposable Kubernetes lab on externally provided Ubuntu, single-node by default, add workers manually and install only experiment-specific add-ons. Infrastructure creation and termination are excluded. Added central lab.conf, independent bootstrap and add-on scripts, Make targets, guarded local reset and compatibility wrappers. Existing learning plan and earlier observations are retained. Offline Bash syntax, Make dry runs, configuration overrides and destructive confirmation checks passed; Traefik 43.4.0 ingress, Gateway HTTP and Gateway TLS values passed the upstream JSON schema. New live cluster, worker join, Gateway traffic, storage and reset validation remain pending. No infrastructure or host changes performed.

## Standalone public repository | 2026-12-28

Moved the complete layered lab snapshot, learning plan and existing checkpoints to naren4b/kubernetes. Preserved earlier technical observations and removed the private lab hostname from the public record. No new runtime evidence is implied.

## Minimal single-node baseline | 2026-12-28

Owner confirmed that only working Kubernetes is needed by default. Both install entry points now skip optional storage and other add-ons. The base waits for node readiness, CoreDNS, kube-proxy and Calico components. TCP 22, 80, 443 and 6443 are infrastructure access requirements, not firewall changes made by the script. HTTP and HTTPS have no default application listener. Offline checks include port defaults and legacy installer dispatch. Live validation is pending.
