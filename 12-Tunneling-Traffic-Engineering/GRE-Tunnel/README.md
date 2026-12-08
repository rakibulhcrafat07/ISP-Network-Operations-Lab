# GRE Tunnel (MikroTik ↔ MikroTik)

Build a **virtual point-to-point link** between two routers across the internet. Once the tunnel is up, the two routers act as if they were connected by a cable, so you can route LANs over it or run OSPF/BGP on it.

> **Status: reference configuration (not lab-tested yet).**
> Written for **RouterOS v7**. All IPs are documentation values.
> ⚠️ Plain GRE is **not encrypted**. For traffic over the internet, use [GRE over IPsec](../GRE-over-IPsec/).

---

## 1. Basic Concepts (Simple English)

### What is tunneling?
**Tunneling** = putting one packet **inside** another packet. The outer packet carries the inner one across a network that does not know (or should not see) the inner addresses.

### What is GRE?
**GRE (Generic Routing Encapsulation, RFC 2784)** is a simple tunneling protocol.
- It wraps the original IP packet in a **GRE header (4 bytes)** and a **new outer IP header (20 bytes)**.
- The outer header uses the routers' **public IPs**. The inner packet keeps the **private LAN IPs**.
- GRE is **IP protocol 47** (not TCP, not UDP, so there are no ports).

```
Original packet:  [ IP 192.168.10.5 → 192.168.20.5 | data ]
Over GRE:         [ IP 203.0.113.10 → 198.51.100.20 | GRE | IP 192.168.10.5 → 192.168.20.5 | data ]
                    outer header (public)            4B     inner packet (private)
```

### Why GRE and not just IPsec?

| Feature | GRE | IPsec (policy-based) |
|---|---|---|
| Creates a real **interface** | ✅ yes | ❌ no |
| Carries **multicast** (OSPF hello, etc.) | ✅ yes | ❌ no |
| Run **OSPF/BGP** over it | ✅ easy | ❌ hard |
| Normal **routing table** decides what goes in | ✅ yes | ❌ uses policies |
| Encryption | ❌ **none** | ✅ yes |

That is why the common design is **GRE over IPsec**: GRE gives the interface and routing, IPsec gives the encryption.

### MTU and MSS
GRE adds **24 bytes** (20 outer IP + 4 GRE). On a normal 1500-byte internet path:
- Tunnel **MTU** = 1500 − 24 = **1476**.
- TCP **MSS** = MTU − 40 (IP + TCP headers) = **1436**.

If MSS is not lowered, large packets get fragmented or dropped. Symptoms: ping works, small pages load, **big downloads or some websites hang**. Fix: **MSS clamping** in mangle.

### Keepalive
GRE has no built-in "is the other side alive?" check. MikroTik **keepalive** sends test packets through the tunnel. If the other side stops answering, the tunnel interface goes **down**, its routes become inactive, and backup routes can take over.

### Key terms

| Term | Meaning |
|---|---|
| **local-address** | Our public IP (outer source) |
| **remote-address** | Other router's public IP (outer destination) |
| **Tunnel IP** | Private IP on the tunnel interface, for example a /30 |
| **IP protocol 47** | GRE. Must be allowed in the firewall from the peer. |
| **MTU** | Largest packet an interface can send without fragmenting |
| **MSS** | Largest TCP payload; set during the TCP handshake |
| **Keepalive** | Liveness check for the tunnel |

---

## 2. Topology

```
 Site A LAN 192.168.10.0/24                         Site B LAN 192.168.20.0/24
          |                                                   |
   [ Router A ]                                         [ Router B ]
   WAN 203.0.113.10  ---------- internet ----------  WAN 198.51.100.20
   GRE-to-SiteB 172.16.255.1/30 ===== GRE ===== GRE-to-SiteA 172.16.255.2/30
```

| Item | Router A | Router B |
|---|---|---|
| Public (WAN) IP | 203.0.113.10 | 198.51.100.20 |
| Tunnel interface | GRE-to-SiteB | GRE-to-SiteA |
| Tunnel IP | 172.16.255.1/30 | 172.16.255.2/30 |
| LAN | 192.168.10.0/24 | 192.168.20.0/24 |
| Route to other LAN | 192.168.20.0/24 via 172.16.255.2 | 192.168.10.0/24 via 172.16.255.1 |

---

## 3. Step-by-Step Configuration (Router A)

### Step 1 — Create the GRE interface
```
/interface gre
add name=GRE-to-SiteB local-address=203.0.113.10 remote-address=198.51.100.20 mtu=1476 keepalive=10s,10 comment="GRE to Site B"
```
- `keepalive=10s,10` → send a keepalive every 10 s; tunnel goes down after 10 missed replies.

### Step 2 — Tunnel IP
```
/ip address
add address=172.16.255.1/30 interface=GRE-to-SiteB comment="GRE tunnel IP"
```

### Step 3 — Route the remote LAN through the tunnel
```
/ip route
add dst-address=192.168.20.0/24 gateway=172.16.255.2 comment="Site B LAN via GRE"
```
(Or run **OSPF** on the GRE interface so routes are learned automatically.)

### Step 4 — Firewall: allow GRE from the peer
```
/ip firewall filter
add chain=input protocol=gre src-address=198.51.100.20 action=accept comment="GRE from Site B" place-before=0
add chain=forward in-interface=GRE-to-SiteB dst-address=192.168.10.0/24 action=accept comment="Site B to Site A LAN" place-before=0
add chain=forward out-interface=GRE-to-SiteB src-address=192.168.10.0/24 action=accept comment="Site A LAN to Site B" place-before=0
```

### Step 5 — NAT bypass
Traffic to the other LAN must **not** be masqueraded:
```
/ip firewall nat
add chain=srcnat out-interface=GRE-to-SiteB action=accept comment="No NAT into GRE" place-before=0
```
(Most masquerade rules use `out-interface=<WAN>`, so GRE traffic is not NATed anyway. This rule makes it explicit.)

### Step 6 — MSS clamping
```
/ip firewall mangle
add chain=forward out-interface=GRE-to-SiteB protocol=tcp tcp-flags=syn action=change-mss new-mss=clamp-to-pmtu passthrough=yes comment="Clamp MSS into GRE"
add chain=forward in-interface=GRE-to-SiteB protocol=tcp tcp-flags=syn action=change-mss new-mss=clamp-to-pmtu passthrough=yes comment="Clamp MSS from GRE"
```
- `clamp-to-pmtu` sets MSS automatically from the outgoing interface MTU (1476 → MSS 1436).

### Router B (mirror image)
```
/interface gre add name=GRE-to-SiteA local-address=198.51.100.20 remote-address=203.0.113.10 mtu=1476 keepalive=10s,10 comment="GRE to Site A"
/ip address add address=172.16.255.2/30 interface=GRE-to-SiteA comment="GRE tunnel IP"
/ip route add dst-address=192.168.10.0/24 gateway=172.16.255.1 comment="Site A LAN via GRE"
```
Plus the same firewall, NAT and mangle rules with the interface name `GRE-to-SiteA` and `src-address=203.0.113.10`.

Full configs: [`configs/router-a.rsc`](configs/router-a.rsc), [`configs/router-b.rsc`](configs/router-b.rsc)

---

## 4. Verification

```
/interface gre print                       # R flag = running
/ping 172.16.255.2 count=5                 # tunnel IP of the other side
/ping 192.168.20.1 src-address=192.168.10.1 count=5
/ip route print where dst-address=192.168.20.0/24
/tool traceroute 192.168.20.1 src-address=192.168.10.1
```

| Check | Good result |
|---|---|
| GRE interface | `R` (running). If keepalive fails, it is not running. |
| Ping tunnel IP | Replies |
| Ping remote LAN from local LAN IP | Replies |
| Traceroute | 2 hops: tunnel peer, then the target |
| MTU test | `/ping 192.168.20.1 size=1476 do-not-fragment` works, `size=1477` fails |

---

## 5. Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| GRE interface not running | Keepalive fails: GRE (protocol 47) blocked, wrong peer IP | Allow `protocol=gre` from the peer on both sides; check the ISP does not block GRE |
| Tunnel up, LAN ping fails | Missing route or forward rule | Add routes both sides; check `forward` chain |
| Ping OK, big transfers hang | MTU/MSS | MSS clamping in mangle; tunnel MTU 1476 |
| Traffic leaves as public IP | Masquerade hits tunnel traffic | NAT bypass for GRE interface |
| Behind NAT, tunnel never comes up | Plain GRE does not pass most NAT devices | Use a public IP on both sides, or EoIP/IPIP over IPsec NAT-T, or WireGuard |

---

## 6. Security Notes

- **GRE has no encryption and no authentication.** Anyone in the path can read the traffic.
- Only accept GRE **from the known peer IP**.
- For internet links, always use **[GRE over IPsec](../GRE-over-IPsec/)**.
