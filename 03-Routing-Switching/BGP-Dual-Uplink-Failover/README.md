# BGP Dual Uplink Failover (MikroTik Lab)

A MikroTik edge router connected to one upstream ISP over **two links**.
The router uses **BGP** to tell the ISP "my public IP block lives here", and gets a **default route** (the way to the internet) back.
The **Primary** link is preferred. If it fails, traffic moves to the **Secondary** link by itself.

The lab also covers LAN, DHCP, DNS, NAT, service hardening and a full firewall.

> **Lab type: config-only.**
> Built step by step on a real **MikroTik hEX (RB750Gr3), RouterOS 7.12.1**, using the Winbox GUI and terminal.
> There were **no uplink cables and no BGP peer**, so BGP sessions and failover were **not live-tested**.
> All IPs and AS numbers are **documentation values** (RFC 5737, RFC 5398, private ranges). No real client data is used.

---

## Table of Contents

1. [Lab Summary](#1-lab-summary)
2. [Basic Concepts (Simple English)](#2-basic-concepts-simple-english)
3. [Topology and IP Plan](#3-topology-and-ip-plan)
4. [Step-by-Step Configuration (with screenshots)](#4-step-by-step-configuration)
5. [Verification](#5-verification)
6. [Config File](#6-config-file)
7. [Mistakes I Made and Lessons Learned](#7-mistakes-i-made-and-lessons-learned)
8. [Pending / Improvements](#8-pending--improvements)

---

## 1. Lab Summary

| Item | Value |
|---|---|
| Router | MikroTik hEX (RB750Gr3) |
| RouterOS | 7.12.1 |
| Identity | `BGP-LAB` |
| Local AS | 65010 |
| Upstream AS | 64500 |
| Public prefix | 203.0.113.0/30 (router uses 203.0.113.1) |
| Uplinks | ether1 = Primary, ether2 = Secondary |
| LAN | ether3, ether4, ether5 in `LAN-Bridge`, 192.168.10.0/24 |
| Management | Winbox 8291, WebFig 8292, other services disabled |

---

## 2. Basic Concepts (Simple English)

### 2.1 What is routing?

A router connects different networks. When a packet arrives, the router looks at the **destination IP** and checks its **routing table** to decide where to send it.

Each line in the routing table says: *"To reach network X, send the packet to gateway Y (or out of interface Z)."*

- **Connected route:** created automatically when you put an IP on an interface. Example: adding `192.168.10.1/24` to `LAN-Bridge` creates a route to `192.168.10.0/24`.
- **Static route:** you type it by hand. Good for small, simple networks.
- **Dynamic route:** learned from a routing protocol like OSPF or BGP. It changes automatically when the network changes.
- **Default route (`0.0.0.0/0`):** the "everything else" route. If no other route matches, the packet goes here. For a client site, the default route usually points to the ISP.

**Longest match wins.** If a packet matches both `0.0.0.0/0` and `192.168.10.0/24`, the router uses the more specific one (`/24`).

**Distance (administrative distance)** decides which source is trusted more when two routes go to the same place. Connected = 0, static = 1, eBGP = 20.

Route flags you will see in MikroTik:

| Flag | Meaning |
|---|---|
| `D` | Dynamic (created by the system or a protocol) |
| `A` | Active (this route is used) |
| `I` | Inactive (not used, for example the cable is unplugged) |
| `c` | Connected |
| `b` | Learned from BGP |
| `H` | Hardware-offloaded |

### 2.2 What is BGP?

**BGP (Border Gateway Protocol)** is the protocol that networks on the internet use to tell each other which IP blocks they own and how to reach them. It is the "routing protocol of the internet".

**Autonomous System (AS):** one network under one admin, with one routing policy. Each AS has a number (**ASN**). In this lab:
- our router = **AS 65010**
- the upstream ISP = **AS 64500**

**eBGP vs iBGP:**
- **eBGP** = BGP between **different** ASes (our case: 65010 ↔ 64500).
- **iBGP** = BGP inside the **same** AS.

**How a BGP session works (simple version):**
1. The two routers open a **TCP connection on port 179**.
2. They exchange **OPEN** messages (AS number, router ID, timers).
3. If everything matches, the session becomes **Established** (`E` flag in MikroTik).
4. They send **UPDATE** messages: "here are the prefixes I can reach".
5. They send **KEEPALIVE** messages regularly. If nothing arrives within the **hold time**, the session goes down and its routes are removed.

**Router ID:** a unique 32-bit ID for the router, written like an IP. We use the public IP `203.0.113.1`.

**Prefix announcement:** we tell the ISP *"203.0.113.0/30 is behind me"*. Then the internet knows to send traffic for that block to us.

**How BGP chooses the best path** (only the parts used here):
1. **Highest Local Preference** wins. Default is 100. It is a **local** setting; it decides which way traffic **leaves** our router.
2. If equal, then shorter AS path, then other tie-breakers.

**In this lab:** both links give us the same default route. The Primary link sets **local-pref 200**, the Secondary keeps **100**. So:
- Both links up → default route goes via **Primary** (200 > 100).
- Primary down → the Primary BGP session drops, its route is removed, and the Secondary route (100) becomes active. **This is the failover.**

**Why BGP and not just two static routes?**
A static route stays "up" as long as the cable has a link, even if the ISP side is broken. BGP checks that the other router is really alive (keepalives), so failover happens when the real path fails. BGP also lets us **announce our own public IP block** to the ISP over both links.

**BGP filters (routing policy):** filters decide what we **accept** (IN) and what we **announce** (OUT).
- **IN filter:** accept only `0.0.0.0/0` from the ISP and reject everything else. This protects the router from a full routing table or wrong routes.
- **OUT filter:** announce only our own `203.0.113.0/30` and reject everything else. This prevents a **route leak** (announcing something that is not ours).

In MikroTik v7, BGP is built from three parts:

| Part | What it is |
|---|---|
| **Template** | Shared settings (AS, router ID) |
| **Connection** | One BGP neighbor (peer IP, remote AS, filters) |
| **Session** | The live state of a connection (Established or not) |

### 2.3 Why a Loopback bridge for the public IP?

The public IP `203.0.113.1/30` sits on an **empty bridge** called `Loopback`. An empty bridge is always "running", so the IP and its route are always active. If the public IP was on the LAN bridge and no LAN device was plugged in, the IP could go inactive and BGP would stop announcing it.

### 2.4 What is a P2P /30 link?

Each uplink is a small **point-to-point** network with a **/30** mask. A /30 has 4 addresses: network, two usable hosts, broadcast. One usable IP for the ISP (`.1`), one for us (`.2`). No IPs are wasted.

### 2.5 What are DHCP and DNS?

- **DHCP** gives each LAN device an IP, gateway and DNS server automatically.
- **DNS** turns names like `google.com` into IP addresses. Without DNS, users cannot browse by name.

### 2.6 What is NAT?

LAN devices use **private IPs** (192.168.10.x). Private IPs are not routed on the internet.
**NAT (Network Address Translation)** changes the **source IP** of outgoing packets to our **public IP** (`203.0.113.1`). Replies come back to the public IP, and the router sends them to the correct LAN device.

- **`src-nat`** = change the source address to a **fixed** IP. Best when the public IP is static (our case).
- **`masquerade`** = change the source address to **whatever IP the out-interface has**. Made for dynamic IPs (PPPoE, DHCP). It uses a little more CPU.

Our rule: *"Traffic from 192.168.10.0/24 that is going out of any interface **except** LAN-Bridge → change source to 203.0.113.1."*
`!LAN-Bridge` means **"not LAN-Bridge"**. This covers both uplinks, so NAT works on Primary and on Secondary.

### 2.7 How the MikroTik firewall works

**Chains:**
- **input** = traffic going **to the router itself** (Winbox, ping to router, BGP, DNS).
- **forward** = traffic going **through** the router (LAN users to the internet).
- **output** = traffic created **by** the router.

**Order matters.** Rules are checked **from top to bottom**. The **first rule that matches** decides what happens, and the rest are skipped.

**Connection states:**
- **new** = first packet of a new connection
- **established** = part of a connection that is already allowed
- **related** = linked to an existing connection (for example FTP data, ICMP errors)
- **invalid** = broken or unknown packet

**Common actions:**

| Action | Meaning |
|---|---|
| `accept` | Allow the packet |
| `drop` | Silently throw it away |
| `add-src-to-address-list` | Put the sender's IP into a list (with a timeout) |
| `tarpit` | Hold the TCP connection open so the attacker wastes time |
| `jump` / `return` | Go to a custom chain, then come back |

**Address lists** are named groups of IPs. A rule can say *"if the source is in list X"*. To change who is allowed, you edit the list, not the rule. Firewall rules can also add IPs to lists automatically (for example, a `blacklist`).

### 2.8 Firewall rules in this lab, explained

**Input chain (protects the router):**

| # | Rule | Why |
|---|---|---|
| 1 | Accept established, related, untracked | Replies to allowed traffic must pass. Fast path. |
| 2 | Drop invalid | Broken packets are often attacks or errors. |
| 3–4 | Accept TCP 179 only from `10.10.10.1` and `10.10.20.1` | Only our two BGP peers may talk BGP to us. |
| 5 | Accept ICMP | Allows ping and traceroute for troubleshooting. |
| 6 | Drop `port scanners` list | IPs caught scanning are blocked for 2 weeks. |
| 7 | Drop UDP 53 from ether1 | Stops outsiders from using the router as a DNS server (DNS amplification). |
| 8 | Drop management ports from anyone **not** in `Remote_Management` | Only trusted ranges can reach Winbox/WebFig/SSH etc. |
| 9 | Drop `blacklist` on management ports | IPs that brute-forced are blocked for 1 day. |
| 10–20 | **Brute-force staging** | See below. |
| 21–27 | **Port-scan detection** | See below. |
| 28 | Tarpit `ddos-attackers` | Slows down IPs that are flooding. |
| 29 | Accept `allowed_to_router` | Trusted ranges may reach the router. |
| 30 | Accept from `LAN-Bridge` | LAN users may reach the router (DNS, Winbox). |
| 31 | **Final drop** | Everything not allowed above is dropped. "Default deny". |

**Brute-force staging (how it works):**
Every **new** connection to a management port moves the source IP one step up: `stage1 → stage2 → … → stage10`. Each stage lasts **1 minute**. If an IP makes more than 10 new connection attempts quickly, it lands in `blacklist` for **1 day**. The rules are written **in reverse order** (stage10 first) so that one packet climbs only one step at a time. One admin IP (`192.0.2.10`) is never blacklisted, so the admin cannot lock themself out.

**Port-scan detection:**
- **PSD (Port Scan Detection):** too many different ports in a short time = scanner.
- **TCP flag checks:** normal traffic never uses some flag combinations. Tools like Nmap do (FIN scan, NULL scan, SYN+FIN, SYN+RST, all flags set). These IPs go to `port scanners` for 2 weeks.

**Forward chain (protects LAN users and the router CPU):**

| Rule | Why |
|---|---|
| **DDoS detect** (`jump` to `detect-ddos`) | New connections are counted per source and destination. Normal rate → `return`. Too many (more than 32/10s with burst 32) → the target goes to `ddos-targets` and the source goes to `ddos-attackers` for 10 minutes. |
| Drop `ddos-attackers` → `ddos-targets` | Blocks the flood. |
| **SYN flood protect** (`jump` to `SYN-Protect`) | Allows up to 400 new TCP SYN per second (burst 5). The rest is dropped. |

### 2.9 Service hardening

- Unused services (**ftp, ssh, telnet, api, api-ssl, www-ssl**) are **disabled**. A closed door cannot be attacked.
- **WebFig** was moved from port 80 to **8292**. Winbox stays on **8291**.
- **Neighbor discovery** is set to `!dynamic`, so the router does not announce itself on dynamic interfaces (PPPoE, VPN).
- The default **`admin`** user was removed and a new full-rights user was created. `admin` is the first name attackers try.

---

## 3. Topology and IP Plan

```
                 Upstream ISP (AS 64500)
            10.10.10.1            10.10.20.1
                 |                      |
          Primary Uplink         Secondary Uplink
          10.10.10.0/30          10.10.20.0/30
          local-pref 200         local-pref 100
                 |                      |
            ether1 .2              ether2 .2
         +--------------------------------------+
         |          BGP-LAB  (AS 65010)          |
         |  Loopback bridge: 203.0.113.1/30      |
         |  router-id: 203.0.113.1               |
         +--------------------------------------+
                 |  ether3 / ether4 / ether5
                 |  LAN-Bridge 192.168.10.1/24
                 |
            LAN clients (DHCP .20 - .254)
```

| Item | Value |
|---|---|
| Public prefix (announced) | 203.0.113.0/30, router `.1` on `Loopback` |
| Primary P2P (ether1) | 10.10.10.0/30, router `.2`, peer `.1` |
| Secondary P2P (ether2) | 10.10.20.0/30, router `.2`, peer `.1` |
| LAN (LAN-Bridge) | 192.168.10.0/24, gateway `.1` |
| DHCP pool | 192.168.10.20 – 192.168.10.254 (`.2`–`.19` kept for static devices) |
| DNS | 192.0.2.53, 192.0.2.54 |
| NTP | 192.0.2.123 |

---

## 4. Step-by-Step Configuration

> MAC addresses and the link-local IPv6 address are blacked out in the screenshots.

### Step 1 — Factory reset

**Why:** start from a clean router. Old settings (default firewall, DHCP client, NAT) can conflict with the new design.

Connect the laptop to **ether3**, open Winbox, connect by **MAC address** (the router has no IP after reset).

```
/system reset-configuration no-defaults=yes skip-backup=yes
```
- `no-defaults=yes` → do not load MikroTik's default config
- `skip-backup=yes` → do not save an automatic backup

| | |
|---|---|
| Before reset (old config, 192.168.88.1) | ![](screenshots/01-reset-01-winbox-neighbors-before-reset.png) |
| System → Reset Configuration | ![](screenshots/01-reset-02-system-reset-menu.png) |
| Tick **No Default Configuration** and **Do Not Backup** | ![](screenshots/01-reset-03-reset-options.png) |
| Confirm | ![](screenshots/01-reset-04-reset-confirm.png) |
| Router reboots (two beeps = boot start + RouterOS ready) | ![](screenshots/01-reset-05-connection-lost-reboot.png) |
| After reset: IP 0.0.0.0, port is plain `ether3` (old bridge gone) | ![](screenshots/01-reset-06-neighbors-after-reset.png) |

### Step 2 — User, identity, clock, NTP

**Why:** the default `admin` user is the first target of brute-force attacks. A clear identity helps in Winbox, logs and neighbor lists. Correct time matters for logs and BGP events.

```
/user add name=<your_user> group=full password="<your_password>"
# log in again as the new user, then:
/user remove [find name=admin]
/system identity set name=BGP-LAB
/system clock set time-zone-name=Asia/Dhaka
/system ntp client set enabled=yes
/system ntp client servers add address=192.0.2.123
```

| | |
|---|---|
| First login after reset | ![](screenshots/02-user-01-login-after-reset.png) |
| RouterOS asks to set a password | ![](screenshots/02-user-02-change-password-prompt.png) |
| Temporary admin password | ![](screenshots/02-user-03-temporary-admin-password.png) |
| System → Users | ![](screenshots/02-user-04-system-users-menu.png) |
| Only default `admin` exists | ![](screenshots/02-user-05-default-admin-user.png) |
| New user, group **full** | ![](screenshots/02-user-06-new-full-user.png) |
| Select `admin` → Remove | ![](screenshots/02-user-07-remove-admin.png) |
| Log in with the new user | ![](screenshots/02-user-08-login-new-user.png) |
| Logged in as the new user | ![](screenshots/02-user-09-logged-in-new-user.png) |
| System → Identity | ![](screenshots/02-identity-01-menu.png) |
| Identity = `BGP-LAB` | ![](screenshots/02-identity-02-set-identity.png) |
| System → Clock | ![](screenshots/02-clock-01-menu.png) |
| Time zone Asia/Dhaka (see Lessons: Autodetect) | ![](screenshots/02-clock-02-timezone.png) |
| System → NTP Client | ![](screenshots/02-ntp-01-menu.png) |
| NTP enabled (status `stopped` = no uplink yet, normal) | ![](screenshots/02-ntp-02-ntp-client.png) |

### Step 3 — Bridges and port comments

**Why:** `LAN-Bridge` joins ether3–5 like a small switch. `Loopback` is an empty bridge that holds the public IP (see 2.3).

```
/interface bridge add name=LAN-Bridge
/interface bridge add name=Loopback
/interface bridge port add bridge=LAN-Bridge interface=ether3
/interface bridge port add bridge=LAN-Bridge interface=ether4
/interface bridge port add bridge=LAN-Bridge interface=ether5
/interface ethernet set [find default-name=ether1] comment="Primary Uplink"
/interface ethernet set [find default-name=ether2] comment="Secondary Uplink"
/interface ethernet set [find default-name=ether3] comment=LAN
```

| | |
|---|---|
| New bridge `LAN-Bridge` | ![](screenshots/03-bridge-01-lan-bridge.png) |
| New bridge `Loopback` | ![](screenshots/03-bridge-02-loopback-bridge.png) |
| Both bridges running (`R`) | ![](screenshots/03-bridge-03-bridge-list.png) |
| Add ether3, ether4, ether5 to LAN-Bridge | ![](screenshots/03-bridge-04-add-ports.png) |
| Ports: ether3 active, ether4/5 inactive (no cable) | ![](screenshots/03-bridge-05-port-list.png) |
| Interface comment | ![](screenshots/03-bridge-06-interface-comment.png) |
| Comments on ether1/2/3 | ![](screenshots/03-bridge-07-interface-list.png) |

### Step 4 — IP addresses

**Why:** every interface needs an IP to talk. Adding an IP also creates a **connected route** automatically.

| Address | Interface | Comment |
|---|---|---|
| 192.168.10.1/24 | LAN-Bridge | Private IP Prefix |
| 10.10.10.2/30 | ether1 | Primary P2P IP |
| 10.10.20.2/30 | ether2 | Secondary P2P IP |
| 203.0.113.1/30 | Loopback | Public IP Prefix |

```
/ip address add address=192.168.10.1/24 interface=LAN-Bridge comment="Private IP Prefix"
/ip address add address=10.10.10.2/30 interface=ether1 comment="Primary P2P IP"
/ip address add address=10.10.20.2/30 interface=ether2 comment="Secondary P2P IP"
/ip address add address=203.0.113.1/30 interface=Loopback comment="Public IP Prefix"
```

| | |
|---|---|
| IP → Addresses | ![](screenshots/04-ip-01-addresses-menu.png) |
| LAN gateway | ![](screenshots/04-ip-02-lan-address.png) |
| Primary P2P | ![](screenshots/04-ip-03-primary-p2p-address.png) |
| All four addresses | ![](screenshots/04-ip-04-address-list.png) |

### Step 5 — DHCP and DNS

**Why:** LAN devices get IP, gateway and DNS automatically (see 2.5).

```
/ip pool add name=LAN-POOL ranges=192.168.10.20-192.168.10.254
/ip dhcp-server add name=LAN-DHCP interface=LAN-Bridge address-pool=LAN-POOL disabled=no
/ip dhcp-server network add address=192.168.10.0/24 gateway=192.168.10.1 dns-server=192.0.2.53,192.0.2.54
/ip dns set servers=192.0.2.53,192.0.2.54
```
Keep **Allow Remote Requests** off on IP → DNS, so the router is not an open DNS resolver.

| | |
|---|---|
| IP → Pool | ![](screenshots/05-dhcp-01-pool-menu.png) |
| New pool | ![](screenshots/05-dhcp-02-new-pool.png) |
| Pool list | ![](screenshots/05-dhcp-03-pool-list.png) |
| IP → DHCP Server | ![](screenshots/05-dhcp-04-dhcp-server-menu.png) |
| New DHCP server on LAN-Bridge | ![](screenshots/05-dhcp-05-new-dhcp-server.png) |
| DHCP server list | ![](screenshots/05-dhcp-06-dhcp-server-list.png) |
| DHCP network: gateway + DNS | ![](screenshots/05-dhcp-07-dhcp-network.png) |
| Network list | ![](screenshots/05-dhcp-08-network-list.png) |

### Step 6 — NAT

**Why:** private LAN IPs must be translated to the public IP to reach the internet (see 2.6).

```
/ip firewall nat add chain=srcnat action=src-nat src-address=192.168.10.0/24 out-interface=!LAN-Bridge to-addresses=203.0.113.1 comment="LAN to Public NAT"
```

| | |
|---|---|
| IP → Firewall | ![](screenshots/06-nat-01-firewall-menu.png) |
| ❌ **Mistake:** the `!` box was not ticked | ![](screenshots/06-nat-02-rule-general-MISTAKE-no-negation.png) |
| Action `src-nat` → 203.0.113.1 | ![](screenshots/06-nat-03-rule-action.png) |
| ❌ List shows `LAN-B...` (not `!LAN-Bridge`) | ![](screenshots/06-nat-04-nat-list-MISTAKE.png) |
| ✅ **Fixed:** `!` ticked, comment added | ![](screenshots/06-nat-05-rule-fixed-negation.png) |

### Step 7 — Services and discovery

**Why:** fewer open services = smaller attack surface (see 2.9).

```
/ip service set ftp disabled=yes
/ip service set ssh disabled=yes
/ip service set telnet disabled=yes
/ip service set api disabled=yes
/ip service set api-ssl disabled=yes
/ip service set www port=8292
/ip neighbor discovery-settings set discover-interface-list=!dynamic
```

| | |
|---|---|
| IP → Services | ![](screenshots/07-services-01-menu.png) |
| WebFig port → 8292 | ![](screenshots/07-services-02-change-www-port.png) |
| Only winbox (8291) and www (8292) enabled | ![](screenshots/07-services-03-service-list.png) |
| IP → Neighbors | ![](screenshots/07-discovery-01-neighbors-menu.png) |
| Default discovery setting | ![](screenshots/07-discovery-02-default-setting.png) |
| Set to `!dynamic` | ![](screenshots/07-discovery-03-not-dynamic.png) |

### Step 8 — Address lists

**Why:** firewall and BGP rules use list names. Lists must exist **before** the rules that use them (see 2.7).

| List | Addresses | Used by |
|---|---|---|
| `Rakibul_Lab_BGP_Network` | 203.0.113.0/30 | BGP output (what we announce) |
| `allowed_to_router` | 192.0.2.0/24, 198.51.100.0/25, 198.51.100.128/25, 192.168.0.0/16, 172.16.0.0/12, 10.0.0.0/8 | Input accept |
| `Remote_Management` | same 6 ranges | Management port protection |

```
/ip firewall address-list
add list=Rakibul_Lab_BGP_Network address=203.0.113.0/30
add list=allowed_to_router address=192.0.2.0/24
add list=allowed_to_router address=198.51.100.0/25
add list=allowed_to_router address=198.51.100.128/25
add list=allowed_to_router address=192.168.0.0/16
add list=allowed_to_router address=172.16.0.0/12
add list=allowed_to_router address=10.0.0.0/8
add list=Remote_Management address=192.0.2.0/24
add list=Remote_Management address=198.51.100.0/25
add list=Remote_Management address=198.51.100.128/25
add list=Remote_Management address=192.168.0.0/16
add list=Remote_Management address=172.16.0.0/12
add list=Remote_Management address=10.0.0.0/8
```

| | |
|---|---|
| CLI paste (one line was cut during paste) | ![](screenshots/08-address-list-01-cli-paste.png) |
| Verified with `print`: all 6 entries correct | ![](screenshots/08-address-list-02-verify-remote-management.png) |

### Step 9 — Firewall

> ⚠️ **Turn on Safe Mode first** (Winbox Safe Mode button or `Ctrl+X` in terminal). If a rule locks you out, the router undoes the changes by itself.

Rules are explained in section **2.8**. Full commands are in [`configs/bgp-dual-uplink-lab.rsc`](configs/bgp-dual-uplink-lab.rsc). Management port list used: `21,22,23,80,443,8291,8292`.

| | |
|---|---|
| Part A — input base rules | ![](screenshots/09-firewall-01-part-a-input-base.png) |
| Part A2 — brute-force staging | ![](screenshots/09-firewall-02-part-a2-bruteforce.png) |
| Part B — scan detection, allow lists, final drop | ![](screenshots/09-firewall-03-part-b-scan-detect-final-drop.png) |
| Part C — forward DDoS and SYN-flood | ![](screenshots/09-firewall-04-part-c-forward-ddos-syn.png) |

### Step 10 — BGP

**Why:** exchange routes with the upstream (see 2.2). Build order: **filters → template → connections**. A connection made before its filter cannot find it.

**Filters:**
```
/routing filter rule
add chain=Rakibul_Lab_Primary_IN rule="if (dst == 0.0.0.0/0) { set bgp-local-pref 200; accept; }"
add chain=Rakibul_Lab_Primary_IN rule="reject;"
add chain=Rakibul_Lab_Primary_OUT rule="if (dst == 203.0.113.0/30) { accept; }"
add chain=Rakibul_Lab_Primary_OUT rule="reject;"
add chain=Rakibul_Lab_Secondary_IN rule="if (dst == 0.0.0.0/0) { accept; }"
add chain=Rakibul_Lab_Secondary_IN rule="reject;"
add chain=Rakibul_Lab_Secondary_OUT rule="if (dst == 203.0.113.0/30) { accept; }"
add chain=Rakibul_Lab_Secondary_OUT rule="reject;"
```
In each chain the `if ... accept` line must come **before** `reject;`, otherwise everything is rejected.

**Template:**
```
/routing bgp template add name=rakibul_lab as=65010 router-id=203.0.113.1
```
RouterOS 7.12.1 has no `/routing bgp instance` menu (it came in later 7.x versions), so AS and router ID go on the template and connections.

**Connections:**

| Field | Primary | Secondary |
|---|---|---|
| Name | `Rakibul_Lab_Primary_Peer` | `Rakibul_Lab_Secondary_Peer` |
| Local address | 10.10.10.2 | 10.10.20.2 |
| Remote address | 10.10.10.1/32 | 10.10.20.1/32 |
| Remote AS | 64500 | 64500 |
| Local role | ebgp | ebgp |
| Input filter | `Rakibul_Lab_Primary_IN` | `Rakibul_Lab_Secondary_IN` |
| Output filter chain | `Rakibul_Lab_Primary_OUT` | `Rakibul_Lab_Secondary_OUT` |
| Output network | `Rakibul_Lab_BGP_Network` | `Rakibul_Lab_BGP_Network` |
| Hold time | default | 3m |
| Routing table | main | main |

The connection uses the **P2P IP**, not the port name. If a link later needs a VLAN interface, the BGP config does not change.

| | |
|---|---|
| Routing filters (CLI) | ![](screenshots/10-bgp-01-routing-filters.png) |
| Template `rakibul_lab` | ![](screenshots/10-bgp-02-template.png) |
| Primary — General | ![](screenshots/10-bgp-03-primary-general.png) |
| Primary — Extra (routing table main) | ![](screenshots/10-bgp-04-primary-extra.png) |
| Primary — Filter + Output Network | ![](screenshots/10-bgp-05-primary-filter.png) |
| Secondary — General | ![](screenshots/10-bgp-06-secondary-general.png) |
| ❌ Hold Time opened but left empty (error, OK disabled) | ![](screenshots/10-bgp-07-secondary-holdtime-error.png) |
| ❌ Output Network missing | ![](screenshots/10-bgp-08-secondary-filter-missing-network.png) |
| ✅ Hold time 3m, routing table main | ![](screenshots/10-bgp-09-secondary-extra-fixed.png) |
| ✅ Output Network added | ![](screenshots/10-bgp-10-secondary-filter-fixed.png) |
| Both connections | ![](screenshots/10-bgp-11-connection-list.png) |

---

## 5. Verification

```
/routing bgp session print
/ip route print
/ip firewall filter print count-only
/system backup save name=BGP-LAB-final
/export file=BGP-LAB-final
```

![](screenshots/11-verify-01-session-routes-firewall-backup.png)

| Check | Result | Meaning |
|---|---|---|
| BGP sessions | empty | No peer connected (expected in this lab) |
| `DAc 192.168.10.0/24` | active | LAN is up |
| `DAc 203.0.113.0/30` | active | Loopback keeps the public IP up |
| `DIcH 10.10.10.0/30`, `10.10.20.0/30` | inactive | No uplink cables |
| Filter rules | 39 | All firewall rules added |
| Files | `.backup` + `.rsc` | Backup and export saved |

**Expected with a live peer (not tested here):**
```
/routing bgp session print                      # both sessions with flag E
/routing bgp advertisements print               # 203.0.113.0/30 sent to peers
/ip route print where dst-address=0.0.0.0/0     # active via 10.10.10.1 (Primary)
/ping 8.8.8.8 src-address=203.0.113.1 count=3
```
**Failover test:** unplug ether1 → after the session drops, the default route should move to 10.10.20.1.

**Backup files:**
- `.backup` = binary, full config including users. Keep it **private**.
- `.rsc` = text export. Shared here **only after sanitizing** (serial number and software ID removed).

---

## 6. Config File

[`configs/bgp-dual-uplink-lab.rsc`](configs/bgp-dual-uplink-lab.rsc)

Removed before publishing: serial number, software ID, user accounts, and default-only lines (wireless profile, hotspot profile, serial port, system note).

---

## 7. Mistakes I Made and Lessons Learned

1. **Forgot Safe Mode before the firewall.** The connection survived, but on a remote router one wrong rule can lock you out. **Always turn on Safe Mode before firewall changes.**
2. **NAT `!` box not ticked.** The rule was saved as `out-interface=LAN-Bridge` instead of `!LAN-Bridge`. Uplink traffic would not be NATed and internet would not work. Always check the list view after saving.
3. **CLI paste cut one line.** One address-list entry was broken during a long paste. Paste in small blocks and verify with `print`.
4. **BGP Secondary had empty fields.** Hold Time was opened but left empty, and Output Network was missing. Without Output Network, the Secondary link would not announce the public prefix.
5. **Time Zone Autodetect** needs internet. With no uplink, the GMT offset stayed at +00:00.
6. **Create address lists before firewall rules.**
7. **Filter order:** `if ... accept` first, `reject` last.
8. **Connect by MAC during setup.** MAC-Winbox works without IP and is not affected by IP service port changes.
9. **Version matters.** The original procedure used RouterOS 7.25.2 (`/routing bgp instance`). On 7.12.1 the same design is built with template + connection only.
10. The NTTN / transport provider only changes **Layer 2** (tagged or untagged VLAN). IP, BGP, NAT and firewall stay the same.

---

## 8. Pending / Improvements

- [ ] Turn off Time Zone Autodetect and set Asia/Dhaka (+06:00) manually.
- [ ] Upgrade RouterOS 7.12.1 to the current stable release.
- [ ] Add a UDP 53 drop rule for **ether2** (Secondary) too.
- [ ] Restrict MAC server / MAC-Winbox to the LAN interface (Tools → MAC Server).
- [ ] Allow ICMP only from `allowed_to_router`, not from everyone.
- [ ] Live test with a peer (for example MikroTik CHR as AS 64500): sessions, advertisements, failover.
