# ISP Network Operations Lab

Practical documentation for MikroTik and ISP networking services: configurations, topologies, verification, and troubleshooting runbooks.

## Structure

| Folder | Topic |
| --- | --- |
| 01-Internet-Services | Dedicated/Home internet, bandwidth distribution |
| 02-Data-Connectivity | MPLS, P2P fiber/radio, VPN, CDBL/IPLC |
| 03-Routing-Switching | Static, OSPF, BGP, VLAN |
| 04-Network-Security | MikroTik, Fortinet, pfSense, Sophos |
| 05-Network-Setup | LAN, WiFi, cabling, data center, CCTV |
| 06-IP-Telephony | SIP, PABX |
| 07-Load-Balancing-HA | SMTP LB, dual-ISP failover |
| 08-DNS | DNS |
| 09-Last-Mile-GPON | OLT/ONU, signal troubleshooting |
| 10-Monitoring | SNMP, Netwatch, logging |
| 11-Troubleshooting-Runbooks | L3 support runbooks |
| 12-Tunneling-Traffic-Engineering | GRE, GRE over IPsec, mangle prerouting, PCC load balancing |

## Sanitization Rule

Remove client names, real public IPs, ASNs, MACs, passwords, and secrets before committing.

## Status

Work in progress.

| Topic | Path | Status |
| --- | --- | --- |
| BGP Dual Uplink Failover | `03-Routing-Switching/BGP-Dual-Uplink-Failover` | Config lab on MikroTik hEX (screenshots) |
| IPsec Site-to-Site | `02-Data-Connectivity/VPN/IPsec-Site-to-Site` | Reference config |
| L2TP/IPsec Remote Access | `02-Data-Connectivity/VPN/L2TP-IPsec` | Reference config |
| Dual ISP Failover (recursive) | `07-Load-Balancing-HA/Dual-ISP-Failover` | Reference config |
| SMTP Load Balancing | `07-Load-Balancing-HA/SMTP-Load-Balancing` | Reference config |
| GRE Tunnel | `12-Tunneling-Traffic-Engineering/GRE-Tunnel` | Reference config |
| GRE over IPsec | `12-Tunneling-Traffic-Engineering/GRE-over-IPsec` | Reference config |
| Mangle + PCC Load Balancing | `12-Tunneling-Traffic-Engineering/Mangle-PCC-Load-Balancing` | Reference config |

"Reference config" = written and reviewed configuration, not yet tested on hardware.
