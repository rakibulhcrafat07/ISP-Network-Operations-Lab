# 12 - Tunneling and Traffic Engineering

Tunnels between sites and steering traffic with mangle / policy-based routing on MikroTik (RouterOS v7).

| Folder | Topic | Status |
|---|---|---|
| [GRE-Tunnel](GRE-Tunnel/) | Plain GRE tunnel, routing over it, MTU/MSS, keepalive | Reference config |
| [GRE-over-IPsec](GRE-over-IPsec/) | Encrypted GRE with `ipsec-secret` or manual IPsec, OSPF over the tunnel | Reference config |
| [Mangle-PCC-Load-Balancing](Mangle-PCC-Load-Balancing/) | Mangle prerouting, connection/routing marks, PCC across two ISPs with failover | Reference config |

Related:
- [IPsec Site-to-Site](../02-Data-Connectivity/VPN/IPsec-Site-to-Site/)
- [Dual ISP Failover](../07-Load-Balancing-HA/Dual-ISP-Failover/)
- [BGP Dual Uplink Failover](../03-Routing-Switching/BGP-Dual-Uplink-Failover/)
