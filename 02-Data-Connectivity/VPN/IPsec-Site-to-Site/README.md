# IPsec Site-to-Site VPN (MikroTik ↔ MikroTik)

Connect two office LANs over the internet with an **encrypted IPsec tunnel**, so devices in Site A and Site B can talk to each other privately as if they were on one network.

> **Status: reference configuration (not lab-tested yet).**
> Written for **RouterOS v7**. All IPs are documentation values (RFC 5737 / RFC 1918). The pre-shared key is a placeholder.

---

## 1. Basic Concepts (Simple English)

### What is a VPN?
A **VPN (Virtual Private Network)** builds a private, protected path across a public network (the internet). Traffic inside the VPN is **encrypted**, so anyone in the middle sees only scrambled data.

### What is IPsec?
**IPsec (IP Security)** is a set of protocols that protects IP packets. It gives:

| Feature | Meaning |
|---|---|
| **Confidentiality** | Data is encrypted (for example AES-256). Nobody in the middle can read it. |
| **Integrity** | Data cannot be changed in transit without detection (hash, for example SHA-256). |
| **Authentication** | Each side proves who it is (pre-shared key or certificates). |
| **Anti-replay** | Old captured packets cannot be sent again. |

### The two phases

IPsec setup happens in **two phases**:

| Phase | Protocol | What it builds | MikroTik menu |
|---|---|---|---|
| **Phase 1** | **IKE** (Internet Key Exchange), UDP 500 / 4500 | A secure **control channel** between the two routers (IKE SA). Both sides authenticate and agree on keys. | `/ip ipsec profile`, `/ip ipsec peer`, `/ip ipsec identity` |
| **Phase 2** | **ESP** (Encapsulating Security Payload), IP protocol 50 | The **data tunnel** that encrypts the real LAN traffic (IPsec SAs). | `/ip ipsec proposal`, `/ip ipsec policy` |

**IKEv1 vs IKEv2:** IKEv2 is newer, faster to set up, more stable and handles NAT better. Use **IKEv2** when both sides support it.

### Key terms

| Term | Meaning |
|---|---|
| **Peer** | The other router (its public IP) |
| **PSK (Pre-Shared Key)** | A shared secret password both routers know. Must be long and random. |
| **SA (Security Association)** | An agreed set of keys and algorithms for one direction of traffic |
| **Policy** | Says **which traffic** goes into the tunnel (source LAN → destination LAN) |
| **Tunnel mode** | The whole original IP packet is encrypted and wrapped in a new IP header. Used for site-to-site. |
| **Transport mode** | Only the payload is encrypted. Used for host-to-host (for example GRE over IPsec). |
| **PFS (Perfect Forward Secrecy)** | New Diffie-Hellman keys for Phase 2, so one stolen key cannot decrypt old traffic |
| **DH group** | Diffie-Hellman group, the math used to agree on keys safely (modp2048 = group 14, ecp256 = group 19) |
| **NAT-T (NAT Traversal)** | If a router is behind NAT, ESP is wrapped in **UDP 4500** so it can pass through NAT |
| **Lifetime** | How long keys are used before new keys are made (rekey) |

### Why the NAT bypass rule is important
Each site has a normal **srcnat/masquerade** rule for internet access. NAT happens **before** IPsec policy matching. If LAN-to-LAN traffic is NATed to the public IP first, it **no longer matches the IPsec policy** (source is not `192.168.10.0/24` any more), so it is **not encrypted** and the tunnel looks "up but not working". The fix is an `accept` rule in **srcnat** for LAN → remote LAN, placed **above** masquerade.

### Why FastTrack matters
**FastTrack** speeds up forwarding by skipping most of the firewall for established connections. If LAN-to-LAN connections get fast-tracked, they can **skip IPsec processing**. Add an `accept` rule for IPsec traffic **before** the FastTrack rule (or exclude it in the raw table).

---

## 2. Topology

```
   Site A LAN                                                  Site B LAN
 192.168.10.0/24                                             192.168.20.0/24
        |                                                           |
   [ Site A Router ]                                         [ Site B Router ]
   LAN 192.168.10.1                                          LAN 192.168.20.1
   WAN 203.0.113.10  ======== IPsec IKEv2 / ESP ========  WAN 198.51.100.20
        |                     (over the internet)                   |
     ISP A                                                       ISP B
```

| Item | Site A | Site B |
|---|---|---|
| WAN (public) IP | 203.0.113.10 | 198.51.100.20 |
| LAN subnet | 192.168.10.0/24 | 192.168.20.0/24 |
| LAN gateway | 192.168.10.1 | 192.168.20.1 |
| IKE version | IKEv2 | IKEv2 |
| Phase 1 | AES-256 / SHA-256 / modp2048, lifetime 1d | same |
| Phase 2 | AES-256-CBC / SHA-256 / PFS modp2048, lifetime 1h | same |

> Both sides must use **matching** Phase 1 and Phase 2 settings, and **mirror-image** policies (A: 10→20, B: 20→10).

---

## 3. Step-by-Step Configuration (Site A)

> ⚠️ Turn on **Safe Mode** before changing firewall rules.

### Step 1 — Phase 1 profile
```
/ip ipsec profile
add name=S2S-P1 hash-algorithm=sha256 enc-algorithm=aes-256 dh-group=modp2048 lifetime=1d nat-traversal=yes
```
- **Why:** defines how the IKE (control) channel is protected.
- `nat-traversal=yes` → works even if one side is behind NAT (uses UDP 4500).

### Step 2 — Peer
```
/ip ipsec peer
add name=Peer-SiteB address=198.51.100.20/32 local-address=203.0.113.10 profile=S2S-P1 exchange-mode=ike2
```
- **Why:** tells the router **who** the other side is and to use **IKEv2**.

### Step 3 — Identity (authentication)
```
/ip ipsec identity
add peer=Peer-SiteB auth-method=pre-shared-key secret="<LONG_RANDOM_PSK>"
```
- **Why:** both sides prove they know the same PSK.
- Use **at least 32 random characters**. Never commit the real key to Git.

### Step 4 — Phase 2 proposal
```
/ip ipsec proposal
add name=S2S-P2 auth-algorithms=sha256 enc-algorithms=aes-256-cbc pfs-group=modp2048 lifetime=1h
```
- **Why:** defines how the real data (ESP) is encrypted.

### Step 5 — Policy (which traffic goes into the tunnel)
```
/ip ipsec policy
add peer=Peer-SiteB src-address=192.168.10.0/24 dst-address=192.168.20.0/24 tunnel=yes action=encrypt level=require proposal=S2S-P2
```
- `tunnel=yes` → **tunnel mode** (whole packet encrypted).
- `level=require` → if no SA exists, traffic is **not** sent in clear text.

### Step 6 — NAT bypass (must be above masquerade)
```
/ip firewall nat
add chain=srcnat src-address=192.168.10.0/24 dst-address=192.168.20.0/24 action=accept comment="IPsec NAT bypass" place-before=0
```

### Step 7 — Firewall
```
/ip firewall filter
add chain=input protocol=udp dst-port=500,4500 src-address=198.51.100.20 action=accept comment="IPsec IKE from Site B" place-before=0
add chain=input protocol=ipsec-esp src-address=198.51.100.20 action=accept comment="IPsec ESP from Site B" place-before=0
add chain=forward ipsec-policy=in,ipsec action=accept comment="Allow decrypted IPsec traffic" place-before=0
add chain=forward ipsec-policy=out,ipsec action=accept comment="Allow traffic going into IPsec" place-before=0
```
- `ipsec-policy=in,ipsec` → matches packets that **arrived through** IPsec (already decrypted).
- `ipsec-policy=out,ipsec` → matches packets that **will be encrypted**.
- Putting these **before FastTrack** keeps IPsec traffic out of the fast path.
- `place-before=0` puts the rule at the **top**. Check the final order with `/ip firewall filter print`.

### Site B (mirror image)
Swap the IPs and subnets:
```
/ip ipsec profile add name=S2S-P1 hash-algorithm=sha256 enc-algorithm=aes-256 dh-group=modp2048 lifetime=1d nat-traversal=yes
/ip ipsec peer add name=Peer-SiteA address=203.0.113.10/32 local-address=198.51.100.20 profile=S2S-P1 exchange-mode=ike2
/ip ipsec identity add peer=Peer-SiteA auth-method=pre-shared-key secret="<LONG_RANDOM_PSK>"
/ip ipsec proposal add name=S2S-P2 auth-algorithms=sha256 enc-algorithms=aes-256-cbc pfs-group=modp2048 lifetime=1h
/ip ipsec policy add peer=Peer-SiteA src-address=192.168.20.0/24 dst-address=192.168.10.0/24 tunnel=yes action=encrypt level=require proposal=S2S-P2
/ip firewall nat add chain=srcnat src-address=192.168.20.0/24 dst-address=192.168.10.0/24 action=accept comment="IPsec NAT bypass" place-before=0
```
Plus the same firewall rules with `src-address=203.0.113.10`.

Full configs: [`configs/site-a.rsc`](configs/site-a.rsc), [`configs/site-b.rsc`](configs/site-b.rsc)

---

## 4. Verification

```
/ip ipsec active-peers print          # state = established
/ip ipsec installed-sa print          # two SAs (in + out) with byte counters increasing
/ip ipsec policy print detail         # ph2-state = established
/ping 192.168.20.1 src-address=192.168.10.1 count=5
/tool traceroute 192.168.20.1 src-address=192.168.10.1
```

| Check | Good result |
|---|---|
| Active peers | Peer-SiteB **established** |
| Installed SA | 2 SAs; `current-bytes` grows when you ping |
| Policy | `ph2-state: established` |
| Ping LAN to LAN | Replies. Traceroute shows **one hop** (the tunnel hides the internet path). |

> Ping **from the LAN IP** (`src-address=192.168.10.1`). A ping from the WAN IP does not match the policy and will not use the tunnel.

---

## 5. Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| Peer not established | UDP 500/4500 blocked, wrong peer IP, wrong PSK | Check firewall input rules, `/log print where topics~"ipsec"` |
| "no proposal chosen" in log | Phase 1 or Phase 2 settings do not match | Make algorithms, DH group and PFS **identical** on both sides |
| Peer established, ph2-state `no-phase2` | Policy subnets are not mirror images | A: 10→20, B: 20→10 |
| SAs up, ping fails | Traffic is NATed before IPsec | Move the NAT bypass rule **above** masquerade |
| Works, then stops for long connections | FastTrack | Accept `ipsec-policy` rules before FastTrack |
| Large downloads slow / some sites hang | MTU/MSS too big for ESP overhead | Clamp TCP MSS (for example 1360) in mangle for tunnel traffic |
| One side behind NAT (private WAN IP) | ESP cannot pass NAT | `nat-traversal=yes` (UDP 4500), use the NAT router's public IP as `address` on the other side |

**Useful logging (temporary):**
```
/system logging add topics=ipsec,!packet action=memory
/log print where topics~"ipsec"
```
Remove the logging rule after troubleshooting.

---

## 6. Security Notes

- Prefer **IKEv2** and **AES-256 + SHA-256**. Avoid DES, 3DES, MD5, SHA-1 and DH groups 1, 2 and 5.
- Use a **long random PSK**, or certificates for many sites.
- Allow IKE/ESP only **from the known peer IP**.
- Never commit the real PSK, real public IPs or client names.

---

## 7. Lessons Learned / Checklist

- [ ] Phase 1 and Phase 2 settings identical on both sides
- [ ] Policies are mirror images
- [ ] NAT bypass rule above masquerade
- [ ] IPsec traffic accepted before FastTrack
- [ ] Firewall allows UDP 500/4500 and ESP from the peer only
- [ ] Test with ping **from the LAN address**
