# GRE over IPsec (Encrypted Routed Tunnel)

Combine **GRE** (a real tunnel interface that can carry routing protocols) with **IPsec** (encryption). This is the standard way to build a **secure, routable** site-to-site link on MikroTik.

> **Status: reference configuration (not lab-tested yet).**
> Written for **RouterOS v7**. All IPs are documentation values; the secret is a placeholder.
> Read [GRE Tunnel](../GRE-Tunnel/) and [IPsec Site-to-Site](../../02-Data-Connectivity/VPN/IPsec-Site-to-Site/) first.

---

## 1. Basic Concepts (Simple English)

### Why combine them?

| | GRE alone | IPsec alone (policy) | **GRE over IPsec** |
|---|---|---|---|
| Encryption | ❌ | ✅ | ✅ |
| Tunnel interface | ✅ | ❌ | ✅ |
| OSPF / BGP / multicast | ✅ | ❌ | ✅ |
| Routing decides traffic | ✅ | ❌ (policies) | ✅ |
| Add a new subnet | add a route | add a new policy on both sides | add a route (or OSPF learns it) |

### How it works
1. The LAN packet is routed into the **GRE interface** and wrapped in GRE (outer IPs = public IPs).
2. IPsec then **encrypts the GRE packet** in **transport mode** (only GRE traffic between the two public IPs is protected).
3. On the other side, IPsec decrypts, then GRE removes its header, and the original packet is routed to the LAN.

```
[ outer IP public→public | ESP | GRE | inner IP private→private | data ]
                           \_______ encrypted by IPsec _________/
```

### The MikroTik shortcut: `ipsec-secret`
On a GRE interface you can set **`ipsec-secret`**. RouterOS then **automatically creates** a dynamic IPsec peer, identity and **transport-mode policy** for GRE between the two public IPs. Both routers need the **same secret**. Fast path must be off for that interface (`allow-fast-path=no`).

This is the fastest way to set it up. The manual way (your own profile/proposal/policy with `protocol=gre`) gives full control over algorithms; both are shown below.

### MTU
Overhead = GRE (24 bytes) + IPsec ESP (roughly 50–80 bytes, depends on algorithms and NAT-T). A safe tunnel MTU is **1400**, with **MSS clamping**.

---

## 2. Topology

```
 Site A LAN 192.168.10.0/24                          Site B LAN 192.168.20.0/24
          |                                                    |
   [ Router A ]  WAN 203.0.113.10  ==== IPsec (ESP) ====  WAN 198.51.100.20  [ Router B ]
                 GRE-SecureB 172.16.254.1/30  ── GRE ──  GRE-SecureA 172.16.254.2/30
                                   OSPF area 0 over GRE
```

| Item | Router A | Router B |
|---|---|---|
| Public IP | 203.0.113.10 | 198.51.100.20 |
| GRE interface | GRE-SecureB | GRE-SecureA |
| Tunnel IP | 172.16.254.1/30 | 172.16.254.2/30 |
| LAN | 192.168.10.0/24 | 192.168.20.0/24 |
| Routing | OSPF over the tunnel (or static) | same |

---

## 3. Method A — Quick setup with `ipsec-secret` (Router A)

### Step 1 — Encrypted GRE interface
```
/interface gre
add name=GRE-SecureB local-address=203.0.113.10 remote-address=198.51.100.20 ipsec-secret="<LONG_RANDOM_PSK>" allow-fast-path=no mtu=1400 keepalive=10s,10 comment="GRE over IPsec to Site B"
```

### Step 2 — Tunnel IP
```
/ip address
add address=172.16.254.1/30 interface=GRE-SecureB comment="GRE over IPsec tunnel IP"
```

### Step 3 — Routing (choose one)

**Static:**
```
/ip route
add dst-address=192.168.20.0/24 gateway=172.16.254.2 comment="Site B LAN via secure GRE"
```

**OSPF (dynamic, learns every LAN automatically):**
```
/routing ospf instance
add name=ospf-1 router-id=172.16.254.1
/routing ospf area
add name=backbone area-id=0.0.0.0 instance=ospf-1
/routing ospf interface-template
add area=backbone interfaces=GRE-SecureB type=ptp
add area=backbone networks=192.168.10.0/24 passive
```
- `type=ptp` → point-to-point network type, no DR/BDR election on a tunnel.
- `passive` on the LAN → advertise the LAN, but do not send OSPF hellos to LAN users.

### Step 4 — Firewall
```
/ip firewall filter
add chain=input protocol=udp dst-port=500,4500 src-address=198.51.100.20 action=accept comment="IKE from Site B" place-before=0
add chain=input protocol=ipsec-esp src-address=198.51.100.20 action=accept comment="ESP from Site B" place-before=0
add chain=input protocol=gre src-address=198.51.100.20 ipsec-policy=in,ipsec action=accept comment="GRE only if decrypted" place-before=0
add chain=input protocol=ospf in-interface=GRE-SecureB action=accept comment="OSPF over secure GRE" place-before=0
add chain=forward in-interface=GRE-SecureB action=accept comment="From Site B" place-before=0
add chain=forward out-interface=GRE-SecureB action=accept comment="To Site B" place-before=0
```
- `ipsec-policy=in,ipsec` on the GRE rule → **unencrypted GRE is dropped**. Only GRE that came through IPsec is accepted.

### Step 5 — MSS clamping
```
/ip firewall mangle
add chain=forward out-interface=GRE-SecureB protocol=tcp tcp-flags=syn action=change-mss new-mss=clamp-to-pmtu passthrough=yes comment="Clamp MSS into secure GRE"
add chain=forward in-interface=GRE-SecureB protocol=tcp tcp-flags=syn action=change-mss new-mss=clamp-to-pmtu passthrough=yes comment="Clamp MSS from secure GRE"
```

### Router B
Mirror image: swap public IPs, use `GRE-SecureA`, tunnel IP `172.16.254.2/30`, OSPF router-id `172.16.254.2`, LAN `192.168.20.0/24`, and the **same** `ipsec-secret`.

Full configs: [`configs/router-a.rsc`](configs/router-a.rsc), [`configs/router-b.rsc`](configs/router-b.rsc)

---

## 4. Method B — Manual IPsec (full control of algorithms)

Use a normal GRE interface **without** `ipsec-secret`, then:
```
/ip ipsec profile add name=GRE-P1 hash-algorithm=sha256 enc-algorithm=aes-256 dh-group=modp2048
/ip ipsec peer add name=Peer-B address=198.51.100.20/32 local-address=203.0.113.10 profile=GRE-P1 exchange-mode=ike2
/ip ipsec identity add peer=Peer-B auth-method=pre-shared-key secret="<LONG_RANDOM_PSK>"
/ip ipsec proposal add name=GRE-P2 auth-algorithms=sha256 enc-algorithms=aes-256-cbc pfs-group=modp2048
/ip ipsec policy add peer=Peer-B src-address=203.0.113.10/32 dst-address=198.51.100.20/32 protocol=gre tunnel=no action=encrypt level=require proposal=GRE-P2
```
- `protocol=gre` + `tunnel=no` → **transport mode**, encrypt only GRE between the two public IPs.

---

## 5. Verification

```
/interface gre print                      # R = running
/ip ipsec active-peers print              # established
/ip ipsec installed-sa print              # byte counters grow during ping
/ip ipsec policy print                    # dynamic (D) policy for GRE in Method A
/routing ospf neighbor print              # state = Full
/ip route print where ospf                # routes learned from the other site
/ping 192.168.20.1 src-address=192.168.10.1 count=5
```

**Prove it is encrypted:** run `/tool torch interface=ether1` (the WAN). You should see **ESP** (or UDP 4500) between the public IPs, **not** GRE (protocol 47).

---

## 6. Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| GRE interface shows an error about fast path | `ipsec-secret` with fast path on | `allow-fast-path=no` |
| No IPsec peer | Secrets differ, UDP 500/4500 blocked | Same secret both sides, allow IKE from the peer |
| IPsec up, GRE down | GRE rule requires `ipsec-policy=in,ipsec` but traffic arrives unencrypted (other side has no secret) | Configure IPsec on **both** routers |
| OSPF stuck in Init/ExStart | MTU mismatch on the tunnel | Same MTU (1400) on both GRE interfaces |
| Large transfers hang | MSS | Clamp MSS |
| Torch shows GRE on WAN | IPsec not applied | Check the policy matches `protocol=gre` and both public IPs |

---

## 7. Notes

- This design scales: add a new LAN at one site and **OSPF advertises it**; no new IPsec policies are needed.
- Use a **different secret** per tunnel.
- WireGuard is a modern alternative; GRE over IPsec remains common for interoperability with Cisco and other vendors.
