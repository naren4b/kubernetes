# Troubleshooting

Start with `make troubleshoot`. It reports local runtime, kubelet, interfaces, routes, sockets, resource pressure, and API health when reachable. It does not change the host or collect private keys, tokens or kubeconfig contents. Logs and events can still contain sensitive details; inspect locally and redact before sharing.

| Symptom | First check |
| --- | --- |
| API unavailable | kubelet and containerd status, static Pods, port 6443, hostname resolution |
| Node NotReady | Calico node Pods, kubelet logs, CNI files and host routes |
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

Fix the cause before `make restart`. Use `make reinstall CONFIRM=yes` only when ready to lose cluster state. Do not reset an upgrade failure as a first response; see [upgrade recovery](upgrade.md).
