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

### Step 8 — Address Lists

#### 8.1 What is an address list?

An **address list** is a **named group of IP addresses or subnets** stored in the router (`/ip firewall address-list`).
It does **not** allow or block anything by itself. It is only a **reference object**: other features (firewall filter, NAT, mangle, BGP) point to it by name.

Think of it like a **variable** in programming:

```
Remote_Management = [192.0.2.0/24, 198.51.100.0/25, ...]
```

A firewall rule can then say: `src-address-list=Remote_Management` → *"if the packet's source IP is inside this group"*.

#### 8.2 Why use address lists instead of typing IPs in every rule?

| Without address list | With address list |
|---|---|
| The same IPs are typed in many rules | IPs are kept in **one place** |
| Adding one new admin IP = editing many rules | Adding one new admin IP = **one new list entry** |
| Easy to make a mistake in one rule | Rules never change, only the list does |
| Hard to read | Rules read like sentences (`!Remote_Management` = "not a management IP") |

#### 8.3 Static vs dynamic entries

- **Static entry:** added by the admin (this step). Stays until removed.
- **Dynamic entry:** added **automatically** by a firewall rule (`action=add-src-to-address-list`) with a **timeout**. When the timeout ends, the entry is deleted. Step 9 uses this for `blacklist`, `stage1`–`stage10`, `port scanners`, `ddos-attackers` and `ddos-targets`. You do **not** create those lists by hand; the firewall creates them.

#### 8.4 Key terms

| Term | Meaning |
|---|---|
| **Subnet / prefix** | A block of IP addresses, written as `network/length`. Example: `192.0.2.0/24` = 192.0.2.0 to 192.0.2.255 (256 addresses). |
| **CIDR** | Classless Inter-Domain Routing. The `/24`, `/30` notation. The number = how many bits are the **network** part. Bigger number = smaller block. |
| **/30** | 4 addresses, 2 usable. Used for point-to-point links and our public block. |
| **RFC 1918** | The private IPv4 ranges: `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`. Not routed on the internet. |
| **RFC 5737** | IP ranges reserved for **documentation**: `192.0.2.0/24`, `198.51.100.0/24`, `203.0.113.0/24`. Used here instead of real ISP IPs. |

#### 8.5 The three lists in this lab

**1. `Rakibul_Lab_BGP_Network`**

| Address | Used by |
|---|---|
| `203.0.113.0/30` | BGP `output.network` (Step 10) |

This is **our public prefix**. BGP reads this list to know **which network to advertise** to the upstream. If we get a new public block later, we add it here and BGP starts advertising it. No BGP change is needed.

**2. `allowed_to_router`**

| Address | What it represents |
|---|---|
| `192.0.2.0/24` | Upstream ISP management range #1 (doc value) |
| `198.51.100.0/25` | Upstream ISP management range #2 (doc value) |
| `198.51.100.128/25` | Upstream ISP management range #3 (doc value) |
| `192.168.0.0/16` | RFC 1918 private |
| `172.16.0.0/12` | RFC 1918 private |
| `10.0.0.0/8` | RFC 1918 private (also covers the P2P links) |

Used by the firewall rule **`ACL_Allowed`**: traffic **to the router** from these sources is accepted (near the end of the input chain).

**3. `Remote_Management`**

Same 6 ranges as `allowed_to_router`.
Used by the rule **`Drop non-mgmt`**: any source **not** in this list that tries a management port (Winbox, WebFig, SSH, Telnet, FTP) is **dropped**.

> **Why two lists with the same IPs?** They have **different jobs**. `allowed_to_router` = general access to the router. `Remote_Management` = who may open management ports. Today they are the same, but later you can make `Remote_Management` smaller (only the NOC IPs) without touching the other one. This is the **principle of least privilege**.

#### 8.6 Commands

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

- `/ip firewall address-list` → move into the address-list menu, so each next line is short.
- `add list=<name> address=<prefix>` → add one entry. If the list name does not exist yet, it is created.
- If you add the **same entry twice**, RouterOS does not create a duplicate.

#### 8.7 Order matters

Create lists **before** the rules that use them. A firewall rule that points to a list that does not exist yet will be added, but it will **not match anything**, so the protection silently does not work.

#### 8.8 Verify

```
/ip firewall address-list print
/ip firewall address-list print where list=Remote_Management
```
Expected: **13 static entries** in total, 6 in `Remote_Management`.

**CLI paste.** One line was cut during a long paste, so it had to be checked:

![](screenshots/08-address-list-01-cli-paste.png)

**Verified with `print`.** All 6 `Remote_Management` entries are correct:

![](screenshots/08-address-list-02-verify-remote-management.png)

---

### Step 9 — Firewall

> ⚠️ **Turn on Safe Mode first** (Winbox **Safe Mode** button, or `Ctrl+X` in the terminal).
> Safe Mode keeps your changes **temporary** until you turn it off. If the Winbox/SSH connection drops (for example a wrong rule blocks you), the router **automatically rolls back** the changes made in Safe Mode.

#### 9.1 How the MikroTik firewall works

The firewall (`/ip firewall filter`) checks packets against a list of **rules**.

**Chains** — where the packet is going:

| Chain | Traffic | Example |
|---|---|---|
| `input` | **To the router itself** | Winbox login, ping to 192.168.10.1, BGP from the ISP, DNS query to the router |
| `forward` | **Through the router** | A LAN PC opening google.com |
| `output` | **From the router itself** | The router sending NTP or BGP packets |

This lab protects `input` (the router) and `forward` (the network behind it).

**Rule order — first match wins.**
Rules are checked **from top to bottom**. When a packet matches a rule with a final action (`accept`, `drop`, `tarpit`), checking **stops**. So:
- Specific rules go **at the top**.
- The **final drop** goes **at the very bottom**.
- `add` always puts a new rule at the **bottom**, so we add rules in the correct order.

**Connection tracking (conntrack) states:**

| State | Meaning |
|---|---|
| `new` | First packet of a new connection (TCP SYN) |
| `established` | Packet belongs to a connection that was already allowed |
| `related` | New connection linked to an existing one (ICMP error, FTP data) |
| `untracked` | Packet marked to skip connection tracking (in the raw table) |
| `invalid` | Packet that does not belong to any known connection or is malformed |

**Actions used in this lab:**

| Action | What it does |
|---|---|
| `accept` | Allow the packet. Stop checking. |
| `drop` | Silently discard the packet. Sender gets no reply. Stop checking. |
| `add-src-to-address-list` | Put the **source IP** into a list for a **timeout**. Checking **continues** to the next rule. |
| `add-dst-to-address-list` | Same, but for the **destination IP**. |
| `tarpit` | Answer TCP with a tiny window and hold the connection, so the attacker's sockets are stuck and wasted. |
| `jump` | Go to a **custom chain**. |
| `return` | Leave the custom chain and go back to the rule after the `jump`. |

**Matchers used in this lab:**

| Matcher | Meaning |
|---|---|
| `protocol=tcp/udp/icmp` | Layer 4 protocol |
| `dst-port=` | Destination port (service) |
| `src-address=` | Source IP |
| `src-address-list=` | Source IP is in this address list |
| `in-interface=` | Interface the packet came in on |
| `!` | **NOT**. Example: `src-address-list=!Remote_Management` = source is **not** in the list |

**Management ports** used in many rules: `21,22,23,80,443,8291,8292`

| Port | Service |
|---|---|
| 21 | FTP |
| 22 | SSH |
| 23 | Telnet |
| 80 | HTTP (default WebFig) |
| 443 | HTTPS |
| 8291 | Winbox |
| 8292 | WebFig (moved in Step 7) |

**Design idea: default deny.** First allow what is needed, then block known-bad traffic, and finally **drop everything else**. Anything not explicitly allowed is blocked.

#### 9.2 Part A — Input chain: base rules (9 rules)

```
/ip firewall filter
add chain=input action=accept connection-state=established,related,untracked comment="Accept established"
add chain=input action=drop connection-state=invalid comment="Drop invalid"
add chain=input action=accept protocol=tcp dst-port=179 src-address=10.10.10.1 comment=BGP-PRI
add chain=input action=accept protocol=tcp dst-port=179 src-address=10.10.20.1 comment=BGP-SEC
add chain=input action=accept protocol=icmp comment=ICMP
add chain=input action=drop src-address-list="port scanners" comment="Drop port scanners"
add chain=input action=drop protocol=udp dst-port=53 in-interface=ether1 comment="Drop DNS from uplink"
add chain=input action=drop protocol=tcp dst-port=21,22,23,80,443,8291,8292 src-address-list=!Remote_Management comment="Drop non-mgmt"
add chain=input action=drop protocol=tcp dst-port=21,22,23,80,443,8291,8292 src-address=!192.0.2.10 src-address-list=blacklist comment="Drop blacklist"
```

| # | Comment | What it does | Why |
|---|---|---|---|
| 1 | Accept established | Accept packets of connections that are already allowed | **Stateful firewall.** Replies are allowed without checking every rule again, which is fast and saves CPU. Must be **first**. |
| 2 | Drop invalid | Drop packets with state `invalid` | Malformed or out-of-state packets are often spoofing, scans or broken sessions. |
| 3 | BGP-PRI | Accept **TCP 179** only from `10.10.10.1` | BGP runs on TCP 179. Only the **Primary peer** may open a BGP session. Anyone else is blocked by the final drop. |
| 4 | BGP-SEC | Accept **TCP 179** only from `10.10.20.1` | Same, for the **Secondary peer**. |
| 5 | ICMP | Accept all ICMP | Ping and traceroute for troubleshooting; ICMP errors (for example "fragmentation needed") for **Path MTU Discovery**. |
| 6 | Drop port scanners | Drop sources in `port scanners` | IPs caught scanning by Part B are blocked for **2 weeks**. This rule is **early** so known scanners are dropped before anything else. |
| 7 | Drop DNS from uplink | Drop **UDP 53** coming in on `ether1` | Stops the router from being an **open DNS resolver**. Open resolvers are abused in **DNS amplification DDoS** attacks. |
| 8 | Drop non-mgmt | Drop management ports from sources **not** in `Remote_Management` | Only trusted ranges may even **try** to log in. Internet scanners never reach the login prompt. |
| 9 | Drop blacklist | Drop management ports from sources in `blacklist` (except `192.0.2.10`) | Blocks IPs caught by the brute-force guard (Part A2) for **1 day**. |

![](screenshots/09-firewall-01-part-a-input-base.png)

#### 9.3 Part A2 — Brute-force protection (11 rules)

**Brute force** = trying many passwords very fast to guess a login.
These rules count **new TCP connections** to management ports per source IP, using address lists as **counters** with a **1-minute timeout**.

```
/ip firewall filter
add chain=input action=add-src-to-address-list address-list=blacklist address-list-timeout=1d connection-state=new protocol=tcp dst-port=21,22,23,80,443,8291,8292 src-address=!192.0.2.10 src-address-list=stage10
add chain=input action=add-src-to-address-list address-list=stage10 address-list-timeout=1m connection-state=new protocol=tcp dst-port=21,22,23,80,443,8291,8292 src-address-list=stage9
add chain=input action=add-src-to-address-list address-list=stage9 address-list-timeout=1m connection-state=new protocol=tcp dst-port=21,22,23,80,443,8291,8292 src-address-list=stage8
add chain=input action=add-src-to-address-list address-list=stage8 address-list-timeout=1m connection-state=new protocol=tcp dst-port=21,22,23,80,443,8291,8292 src-address-list=stage7
add chain=input action=add-src-to-address-list address-list=stage7 address-list-timeout=1m connection-state=new protocol=tcp dst-port=21,22,23,80,443,8291,8292 src-address-list=stage6
add chain=input action=add-src-to-address-list address-list=stage6 address-list-timeout=1m connection-state=new protocol=tcp dst-port=21,22,23,80,443,8291,8292 src-address-list=stage5
add chain=input action=add-src-to-address-list address-list=stage5 address-list-timeout=1m connection-state=new protocol=tcp dst-port=21,22,23,80,443,8291,8292 src-address-list=stage4
add chain=input action=add-src-to-address-list address-list=stage4 address-list-timeout=1m connection-state=new protocol=tcp dst-port=21,22,23,80,443,8291,8292 src-address-list=stage3
add chain=input action=add-src-to-address-list address-list=stage3 address-list-timeout=1m connection-state=new protocol=tcp dst-port=21,22,23,80,443,8291,8292 src-address-list=stage2
add chain=input action=add-src-to-address-list address-list=stage2 address-list-timeout=1m connection-state=new protocol=tcp dst-port=21,22,23,80,443,8291,8292 src-address-list=stage1
add chain=input action=add-src-to-address-list address-list=stage1 address-list-timeout=1m connection-state=new protocol=tcp dst-port=21,22,23,80,443,8291,8292
```

**How it works, attempt by attempt:**

| Attempt | Source IP is in | Rule that matches | Result |
|---|---|---|---|
| 1st | (nothing) | last rule | added to `stage1` |
| 2nd | `stage1` | `stage2` rule | added to `stage2` |
| 3rd | `stage2` | `stage3` rule | added to `stage3` |
| … | … | … | … |
| 10th | `stage9` | `stage10` rule | added to `stage10` |
| 11th | `stage10` | first rule | added to **`blacklist` for 1 day** |
| 12th+ | `blacklist` | Part A rule 9 | **dropped** |

**Why are the rules written in reverse order (stage10 first)?**
`add-src-to-address-list` does **not stop** rule checking. If `stage1` was at the top, one packet would be added to `stage1`, then immediately match the `stage2` rule, then `stage3`… and reach `blacklist` with **one single packet**. Writing them **from highest to lowest** means each packet climbs **only one step**.

**Why the 1-minute timeout?**
Each stage expires after 1 minute. A normal admin who opens Winbox a few times is never blacklisted. Only fast, repeated attempts climb all 10 stages before they expire.

**Why is `192.0.2.10` excluded (`src-address=!192.0.2.10`)?**
It is the **admin/NOC jump host**. It must never be locked out, even if it reconnects many times (for example a monitoring tool).

![](screenshots/09-firewall-02-part-a2-bruteforce.png)

#### 9.4 Part B — Port-scan detection, DoS tarpit, allow lists, final drop (11 rules)

**Port scanning** = an attacker probes many ports to find open services (tools like **Nmap**).

```
/ip firewall filter
add chain=input action=add-src-to-address-list address-list="port scanners" address-list-timeout=2w protocol=tcp psd=21,3s,3,1 comment="Port scanners to list"
add chain=input action=add-src-to-address-list address-list="port scanners" address-list-timeout=2w protocol=tcp tcp-flags=fin,!syn,!rst,!psh,!ack,!urg comment="NMAP FIN Stealth scan"
add chain=input action=add-src-to-address-list address-list="port scanners" address-list-timeout=2w protocol=tcp tcp-flags=fin,syn comment="SYN/FIN scan"
add chain=input action=add-src-to-address-list address-list="port scanners" address-list-timeout=2w protocol=tcp tcp-flags=syn,rst comment="SYN/RST scan"
add chain=input action=add-src-to-address-list address-list="port scanners" address-list-timeout=2w protocol=tcp tcp-flags=fin,psh,urg,!syn,!rst,!ack comment="FIN/PSH/URG scan"
add chain=input action=add-src-to-address-list address-list="port scanners" address-list-timeout=2w protocol=tcp tcp-flags=fin,syn,rst,psh,ack,urg comment="ALL/ALL scan"
add chain=input action=add-src-to-address-list address-list="port scanners" address-list-timeout=2w protocol=tcp tcp-flags=!fin,!syn,!rst,!psh,!ack,!urg comment="NMAP NULL scan"
add chain=input action=tarpit protocol=tcp connection-limit=3,32 src-address-list=ddos-attackers comment="DoS tarpit"
add chain=input action=accept src-address-list=allowed_to_router comment=ACL_Allowed
add chain=input action=accept in-interface=LAN-Bridge comment=LAN
add chain=input action=drop comment="final drop"
```

**TCP flags (quick refresher):**
`SYN` = start a connection · `ACK` = acknowledge · `FIN` = finish · `RST` = reset/abort · `PSH` = push data now · `URG` = urgent data.
Normal TCP never uses some combinations, for example `SYN+FIN` (start and finish at once) or **no flags at all**. Scanners send these on purpose to bypass simple firewalls and fingerprint the OS.

| Comment | Detects | How |
|---|---|---|
| Port scanners to list | **Generic port scan** | `psd=21,3s,3,1` = **Port Scan Detection**. Weight threshold 21 within 3 seconds. Each packet to a **high port** (≥1024) weighs 1, to a **low port** weighs 3. Hitting 7 low ports or 21 high ports in 3s = scanner. |
| NMAP FIN Stealth scan | `nmap -sF` | Only `FIN` set, no `SYN/ACK`. Closed ports answer RST, open ports stay silent. |
| SYN/FIN scan | Illegal flags | `SYN` + `FIN` together never happens in real traffic. |
| SYN/RST scan | Illegal flags | `SYN` + `RST` together never happens in real traffic. |
| FIN/PSH/URG scan | `nmap -sX` (**Xmas scan**) | FIN, PSH and URG "lit up like a Christmas tree". |
| ALL/ALL scan | All flags set | Never valid. |
| NMAP NULL scan | `nmap -sN` | **No flags** at all. Never valid. |

All of these add the source IP to `port scanners` for **2 weeks**. Part A rule 6 then drops them.

| Comment | What it does | Why |
|---|---|---|
| DoS tarpit | For sources in `ddos-attackers` with more than **3 TCP connections** (counted per /32), use `tarpit` | `connection-limit=3,32` = limit 3, address mask /32 (per single IP). `tarpit` keeps the attacker's connections hanging, so the **attacker** wastes resources instead of the router. |
| ACL_Allowed | Accept sources in `allowed_to_router` | Trusted ranges (ISP NOC, private) may reach the router. |
| LAN | Accept everything coming in on `LAN-Bridge` | LAN users need the router for **DHCP, DNS, gateway ping, Winbox**. |
| **final drop** | **Drop everything else** | **Default deny.** This must be the **last** rule in the input chain. |

![](screenshots/09-firewall-03-part-b-scan-detect-final-drop.png)

#### 9.5 Part C — Forward chain: DDoS and SYN-flood protection (8 rules)

These rules protect the **network behind the router** and the router's **connection table**.

```
/ip firewall filter
add chain=forward action=jump jump-target=detect-ddos connection-state=new comment="DDoS detect"
add chain=detect-ddos action=return dst-limit=32,32,src-and-dst-addresses/10s
add chain=detect-ddos action=add-dst-to-address-list address-list=ddos-targets address-list-timeout=10m
add chain=detect-ddos action=add-src-to-address-list address-list=ddos-attackers address-list-timeout=10m
add chain=forward action=drop connection-state=new dst-address-list=ddos-targets src-address-list=ddos-attackers
add chain=forward action=jump jump-target=SYN-Protect connection-state=new protocol=tcp tcp-flags=syn comment="SYN Flood protect"
add chain=SYN-Protect action=accept connection-state=new protocol=tcp tcp-flags=syn limit=400,5
add chain=SYN-Protect action=drop connection-state=new protocol=tcp tcp-flags=syn
```

**DDoS detection (rules 1–5):**

1. Every **new** forwarded connection **jumps** to the custom chain `detect-ddos`.
2. `dst-limit=32,32,src-and-dst-addresses/10s` → a **rate limiter** (token bucket) kept **per source + destination pair**:
   - rate **32 new connections per second**, burst **32**, counters expire after **10 s** of inactivity.
   - **Under the limit** → `return` to the forward chain = **normal traffic**, nothing happens.
3. **Over the limit** → the rule does not match, so the packet falls to the next rules:
   - destination IP → `ddos-targets` (10 min)
   - source IP → `ddos-attackers` (10 min)
4. Back in `forward`: new connections **from** `ddos-attackers` **to** `ddos-targets` are **dropped** for 10 minutes. Part B's tarpit also slows these sources if they attack the router itself.

**SYN-flood protection (rules 6–8):**

A **SYN flood** sends huge numbers of TCP `SYN` packets (connection requests) and never finishes the handshake. This fills the **connection-tracking table** and the target's memory.

1. New TCP `SYN` packets **jump** to `SYN-Protect`.
2. `limit=400,5` → accept up to **400 SYN per second**, burst **5**.
3. Anything above that rate → **drop**.

**Custom chain** (`detect-ddos`, `SYN-Protect`) = a user-made sub-list of rules, like a **function**. `jump` calls it, `return` (or reaching the end of it) goes back.

![](screenshots/09-firewall-04-part-c-forward-ddos-syn.png)

#### 9.6 Full rule order (input chain)

```
 1  accept  established / related / untracked
 2  drop    invalid
 3  accept  BGP TCP 179 from 10.10.10.1
 4  accept  BGP TCP 179 from 10.10.20.1
 5  accept  ICMP
 6  drop    port scanners
 7  drop    UDP 53 on ether1
 8  drop    mgmt ports from !Remote_Management
 9  drop    mgmt ports from blacklist (except 192.0.2.10)
10–20       brute-force staging (stage10 → stage1)
21–27       port-scan detection
28  tarpit  ddos-attackers
29  accept  allowed_to_router
30  accept  in-interface LAN-Bridge
31  drop    final drop
```
Input = **31** rules, forward + custom chains = **8** rules, total = **39**.

#### 9.7 Verify

```
/ip firewall filter print count-only     # expect 39
/ip firewall filter print where chain=input
```
Then open a **new** Winbox window and log in. If it works, turn **Safe Mode off** to make the changes permanent.

---

### Step 10 — BGP

#### 10.1 Key BGP terms

| Term | Meaning |
|---|---|
| **BGP** | Border Gateway Protocol (BGP-4, RFC 4271). The routing protocol **between** networks on the internet. A **path-vector** protocol. |
| **AS / ASN** | Autonomous System / its number. Our router = **AS 65010** (private range), upstream = **AS 64500** (documentation range). |
| **eBGP** | BGP between **different** ASes. Our case. |
| **iBGP** | BGP inside the **same** AS. Not used here. |
| **Peer / neighbor** | The router on the other side of a BGP session. |
| **TCP 179** | BGP runs over TCP port 179 (allowed in firewall rules 3–4). |
| **Router ID** | A unique 32-bit ID for the BGP speaker, written like an IPv4 address. We use `203.0.113.1`. |
| **Prefix / NLRI** | A network being advertised, for example `203.0.113.0/30`. NLRI = Network Layer Reachability Information. |
| **Advertise / announce** | Tell the peer "this prefix is reachable through me". |
| **Default route** | `0.0.0.0/0`, the route used when nothing more specific matches. |
| **Local Preference** | BGP attribute used **inside your own router/AS** to choose the **exit** path. **Higher wins.** Default = 100. |
| **Hold time** | How long to wait without a KEEPALIVE before declaring the peer dead. Default 180 s (3 min); keepalive is usually 1/3 of hold time. |
| **Routing policy / filter** | Rules that decide which routes are **accepted (IN)** and **advertised (OUT)**. |
| **Route leak** | Advertising prefixes you do not own or should not pass on. OUT filters prevent this. |

**BGP session states (FSM):** `Idle → Connect → Active → OpenSent → OpenConfirm → Established`. Only **Established** (`E` flag in MikroTik) exchanges routes.

#### 10.2 What we want BGP to do

| Direction | Primary (ether1) | Secondary (ether2) |
|---|---|---|
| **IN** (accept from ISP) | only `0.0.0.0/0`, set **local-pref 200** | only `0.0.0.0/0`, keep **local-pref 100** |
| **OUT** (advertise to ISP) | only `203.0.113.0/30` | only `203.0.113.0/30` |

**Outbound traffic (LAN → internet):** both links give a default route. The router picks the **highest local-pref** → **Primary (200)**. If the Primary session goes down, its route is withdrawn and the **Secondary (100)** route becomes active. This is the **automatic failover**.

**Inbound traffic (internet → our public IP):** we advertise `203.0.113.0/30` on **both** links, so the internet can reach us through either one. (Which link the ISP prefers for inbound is the ISP's choice; it can be influenced later with AS-path prepending or BGP communities.)

#### 10.3 Build order: filters → template → connections

A BGP connection references filter chains **by name**. Create the filters **first**, so the connection finds them as soon as it starts.

#### 10.4 Routing filters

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

RouterOS v7 uses a small **scripting language** for routing filters (`if`, `set`, `accept`, `reject`). A **chain** is a named list of rules, checked from top to bottom; the first `accept` or `reject` ends the check.

| Chain | Rule 1 | Rule 2 | Result |
|---|---|---|---|
| `Rakibul_Lab_Primary_IN` | if prefix is `0.0.0.0/0` → set **local-pref 200**, accept | reject | Only the default route is learned from Primary, with priority 200 |
| `Rakibul_Lab_Primary_OUT` | if prefix is `203.0.113.0/30` → accept | reject | Only our public block is advertised on Primary |
| `Rakibul_Lab_Secondary_IN` | if prefix is `0.0.0.0/0` → accept | reject | Only the default route from Secondary, default local-pref 100 |
| `Rakibul_Lab_Secondary_OUT` | if prefix is `203.0.113.0/30` → accept | reject | Only our public block is advertised on Secondary |

**Why the final `reject;`?**
It is an **explicit deny**. If the ISP accidentally sends a **full routing table** (~1 million IPv4 routes) or wrong routes, the small hEX router would run out of memory. The IN filter keeps only one route. On OUT, it prevents a **route leak**.

**Why order matters:** if `reject;` was first, every route would be rejected before the `if` rule is ever checked.

![](screenshots/10-bgp-01-routing-filters.png)

#### 10.5 BGP template

```
/routing bgp template add name=rakibul_lab as=65010 router-id=203.0.113.1
```

A **template** stores **shared settings** for many connections (like a parent class). Connections that use `templates=rakibul_lab` inherit `as=65010` and `router-id=203.0.113.1`.

The `default` template you see in the list is created by RouterOS itself. It is not used by our connections.

> **Version note:** RouterOS **7.12.1** has no `/routing bgp instance` menu (it was added in later 7.x releases). On this version, AS and router ID are set on the **template** and on each **connection**.

![](screenshots/10-bgp-02-template.png)

#### 10.6 BGP connections

```
/routing bgp connection
add name=Rakibul_Lab_Primary_Peer templates=rakibul_lab as=65010 router-id=203.0.113.1 local.address=10.10.10.2 local.role=ebgp remote.address=10.10.10.1/32 remote.as=64500 routing-table=main input.filter=Rakibul_Lab_Primary_IN output.filter-chain=Rakibul_Lab_Primary_OUT output.network=Rakibul_Lab_BGP_Network
add name=Rakibul_Lab_Secondary_Peer templates=rakibul_lab as=65010 router-id=203.0.113.1 local.address=10.10.20.2 local.role=ebgp remote.address=10.10.20.1/32 remote.as=64500 hold-time=3m routing-table=main input.filter=Rakibul_Lab_Secondary_IN output.filter-chain=Rakibul_Lab_Secondary_OUT output.network=Rakibul_Lab_BGP_Network
```

**Each parameter explained:**

| Parameter | Primary | Secondary | Meaning |
|---|---|---|---|
| `name` | `Rakibul_Lab_Primary_Peer` | `Rakibul_Lab_Secondary_Peer` | Friendly name |
| `templates` | `rakibul_lab` | `rakibul_lab` | Inherit AS and router ID |
| `as` | 65010 | 65010 | **Our** ASN |
| `router-id` | 203.0.113.1 | 203.0.113.1 | Our BGP identifier |
| `local.address` | 10.10.10.2 | 10.10.20.2 | **Source IP** of the BGP TCP session (our side of the /30) |
| `local.role` | ebgp | ebgp | Session type = external BGP |
| `remote.address` | 10.10.10.1/32 | 10.10.20.1/32 | Peer IP (the ISP side of the /30) |
| `remote.as` | 64500 | 64500 | Peer's ASN. Must match what the peer sends in its OPEN message, or the session fails. |
| `hold-time` | default (3m) | 3m | Peer declared dead after this time without keepalives |
| `routing-table` | main | main | Install learned routes in the **main** routing table |
| `input.filter` | `…_Primary_IN` | `…_Secondary_IN` | Filter for **received** routes |
| `output.filter-chain` | `…_Primary_OUT` | `…_Secondary_OUT` | Filter for **advertised** routes |
| `output.network` | `Rakibul_Lab_BGP_Network` | `Rakibul_Lab_BGP_Network` | **Address list** of prefixes to **originate** (advertise as our own) |

**Why bind to the P2P IP and not the interface?**
BGP uses `local.address` and `remote.address`. If the transport later changes (for example the NTTN asks for a **tagged VLAN**), only the IP moves to the new VLAN interface. The BGP config **does not change**.

**Why `output.network` and not `redistribute connected`?**
`output.network` advertises **only** what is in the address list. `redistribute connected` would also advertise the LAN and the P2P subnets, which must **not** leave the router.

**Why is the prefix active even with no LAN devices?**
`203.0.113.0/30` sits on the `Loopback` bridge (Step 3/4), which is always running. BGP only advertises prefixes that exist as **active routes** in the routing table, so this keeps the advertisement stable.

**Primary connection (GUI):**

| Tab | Screenshot |
|---|---|
| General: AS, router ID, remote address/AS, local address, role | ![](screenshots/10-bgp-03-primary-general.png) |
| Extra: routing table `main` | ![](screenshots/10-bgp-04-primary-extra.png) |
| Filter: input filter, output filter, **output network** | ![](screenshots/10-bgp-05-primary-filter.png) |

**Secondary connection (GUI), including mistakes:**

| Step | Screenshot |
|---|---|
| General tab | ![](screenshots/10-bgp-06-secondary-general.png) |
| ❌ **Hold Time** field opened but left **empty** → red error, OK button disabled | ![](screenshots/10-bgp-07-secondary-holdtime-error.png) |
| ❌ **Output Network missing** → Secondary would not advertise our prefix | ![](screenshots/10-bgp-08-secondary-filter-missing-network.png) |
| ✅ Hold Time `00:03:00`, routing table `main` | ![](screenshots/10-bgp-09-secondary-extra-fixed.png) |
| ✅ Output Network `Rakibul_Lab_BGP_Network` added | ![](screenshots/10-bgp-10-secondary-filter-fixed.png) |

**Both connections:**

![](screenshots/10-bgp-11-connection-list.png)

#### 10.7 Verify

```
/routing filter rule print           # 8 rules
/routing bgp template print          # rakibul_lab, AS 65010
/routing bgp connection print        # 2 connections
/routing bgp session print           # empty in this lab (no peer)
```

**With a live peer you would also check:**

```
/routing bgp session print                       # both sessions show E (Established)
/routing bgp advertisements print                # 203.0.113.0/30 sent to both peers
/ip route print where dst-address=0.0.0.0/0      # active route via 10.10.10.1 (local-pref 200)
```
**Failover test:** disable or unplug `ether1`. After the session drops (immediately on link-down, or after the hold time if the link stays up), the default route should switch to `10.10.20.1`.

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
