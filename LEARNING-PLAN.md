# Learning plan

Objective: understand Kubernetes security and networking from Linux upwards. For each lab: explain the concept, show the architecture, implement, inspect evidence and validate understanding. This is a proposed sequence, not completed work.

| Lab | Topic |
| --- | --- |
| 00 | Cluster bootstrap |
| 01 | Control-plane components |
| 02 | Static Pods and manifests |
| 03 | containerd, CRI and crictl |
| 04 | Linux namespaces and cgroups |
| 05 | etcd internals |
| 06 | Pod networking and veth pairs |
| 07 | CNI architecture and execution flow |
| 08 | IPAM and Pod IP allocation |
| 09 | Linux routing tables |
| 10 | iptables and nftables |
| 11 | kube-proxy internals |
| 12 | ClusterIP, NodePort and LoadBalancer |
| 13 | CoreDNS and service discovery |
| 14 | EndpointSlices |
| 15 | NetworkPolicy |
| 16 | Ingress and Gateway API |
| 17 | Calico BGP and IPIP |
| 18 | Packet tracing with tcpdump |
| 19 | Cilium and eBPF |
| 20 | Kubernetes PKI and certificates |
| 21 | API server authentication |
| 22 | RBAC and authorization |
| 23 | Service accounts and JWT tokens |
| 24 | Certificate Signing Requests |
| 25 | Admission controllers |
| 26 | Pod Security Admission |
| 27 | SecurityContext |
| 28 | Linux capabilities |
| 29 | Seccomp and AppArmor |
| 30 | Secrets encryption at rest |
| 31 | API audit logging |
| 32 | Namespace and tenant isolation |
| 33 | Mutual TLS |
| 34 | Security hardening |
| 35 | CIS benchmarks |

Labs 01–05 cover internals, 06–19 networking and 20–35 security. Cross-node routing, BGP, overlay networking and HA need additional nodes. LoadBalancer, Ingress and Gateway API need suitable implementations. Cilium should use a separate cluster or a planned migration. Keep the baseline available before disruptive exercises.
