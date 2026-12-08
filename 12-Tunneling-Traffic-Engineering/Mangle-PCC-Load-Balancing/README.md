# Mangle + Prerouting: PCC Load Balancing (Two ISPs Active)

Use **both internet links at the same time**. New connections are split between ISP1 and ISP2 with **PCC (Per Connection Classifier)** in the **mangle prerouting** chain. If one ISP fails, all traffic moves to the other.

> **Status: reference configuration (not lab-tested yet).**
> Written for **RouterOS v7** (routing tables + routing marks). WAN IPs are documentation values.

---

## 1. Basic Concepts (Simple English)

### What is mangle?
**Mangle** (`/ip firewall mangle`) is the part of the firewall that **marks or changes packets** without allowing or blocking them. Marks are **internal labels** that only the router sees. Other features (routing, queues, NAT, filter) then act on those labels.

| Mark type | What it labels | Used for |
|---|---|---|
| **connection-mark** | A whole connection (all its packets, both directions) | Remember a decision for the whole connection |
| **routing-mark** | One packet | Tell the router **which routing table** to use (policy-based routing) |
| **packet-mark** | One packet | Queues / bandwidth control |

Mangle can also change packet fields, for example **change-mss**, **change-ttl**, **change-dscp**.

### Packet flow and the mangle chains
Every packet passes through these points. Mangle has a chain at each one:

```
                 ┌──────────── to the router itself ─────────────┐
 packet in →  PREROUTING → [routing decision] → INPUT → router process
                                   │
                                   └─→ FORWARD → POSTROUTING → packet out
 router-made packet → OUTPUT → [routing decision] → POSTROUTING → packet out
```

| Chain | When | Typical use |
|---|---|---|
| **prerouting** | Right after the packet arrives, **before the routing decision** | **routing-mark** (policy routing, PCC), connection-mark |
| input | Packet is for the router itself | Mark router-bound traffic |
| forward | Packet passes through the router | change-mss, packet-mark for queues |
| **output** | Packet created by the router | routing-mark for the router's own replies |
| postrouting | Just before leaving | packet-mark for queues, DSCP |

**Why prerouting for load balancing?** A routing-mark must be set **before** the router chooses the route. Prerouting is the last chance to do that for forwarded traffic.

### Policy-based routing (PBR)
Normally the router chooses a route by **destination IP only**, using the **main** table. With PBR, we create **extra routing tables** (`to-ISP1`, `to-ISP2`). Mangle gives each packet a **routing-mark** with the table name, and the router looks up the route **in that table**.

### What is PCC?
**PCC (Per Connection Classifier)** splits traffic into groups using a **hash** of chosen packet fields.

```
per-connection-classifier=both-addresses-and-ports:2/0
                          └──── fields to hash ───┘ │ └ which group (remainder)
                                                    └ number of groups
```

- `:2/0` and `:2/1` → two groups, about 50/50.
- `:3/0`, `:3/1`, `:3/2` → three groups (use two of them for ISP1 and one for ISP2 to get a 2:1 ratio).
- The hash for one connection is always the same, so **all packets of a connection stay on the same ISP**.

**Classifier options:**

| Classifier | Behaviour | Good for |
|---|---|---|
| `src-address` | One LAN user always uses the same ISP | Banking, sites that break when the IP changes |
| `both-addresses` | Same user + same server = same ISP | Good general choice |
| `both-addresses-and-ports` | Spreads best (every connection can differ) | Max balancing; may break some HTTPS/login sessions |

### Why connection marks first, routing marks second
1. On the **first packet**, PCC chooses ISP1 or ISP2 → **mark the connection**.
2. For **every packet** (including replies), turn the connection-mark into a **routing-mark**.

This keeps the whole connection on one ISP. If you routing-marked with PCC directly, packets of one connection could take different ISPs and NAT would break.

### Two traps
- **Traffic coming in from a WAN** (port forwarding, Winbox from outside) must **reply through the same WAN**. We mark connections by `in-interface` and route replies with the output chain.
- **FastTrack** skips mangle for established connections. With PCC, FastTrack must be **disabled**, or limited to unmarked connections.

### Key terms

| Term | Meaning |
|---|---|
| **passthrough=yes** | After this rule, keep checking the next mangle rules |
| **passthrough=no** | Stop checking mangle rules for this packet |
| **connection-mark=no-mark** | Only connections not yet classified |
| **dst-address-type=!local** | Destination is not one of the router's own IPs |
| **Routing table (fib)** | Extra routing table used for forwarding |

---

## 2. Topology

```
        ISP1  gw 203.0.113.1                     ISP2  gw 198.51.100.1
               |                                         |
        ether1 203.0.113.2/30                    ether2 198.51.100.2/30
           +----------------------------------------------------+
           |                   MikroTik                         |
           |   tables: main, to-ISP1, to-ISP2                   |
           +----------------------------------------------------+
                         LAN-Bridge 192.168.10.1/24
                                    |
                           LAN users 192.168.10.0/24
```

| Item | ISP1 | ISP2 |
|---|---|---|
| Interface | ether1 | ether2 |
| WAN IP | 203.0.113.2/30 | 198.51.100.2/30 |
| Gateway | 203.0.113.1 | 198.51.100.1 |
| Connection mark | ISP1-conn | ISP2-conn |
| Routing table | to-ISP1 | to-ISP2 |
| PCC group | `:2/0` | `:2/1` |

---

## 3. Step-by-Step Configuration

> ⚠️ Turn on **Safe Mode**. A wrong mangle rule can cut internet for all users.

### Step 1 — Routing tables
```
/routing table
add name=to-ISP1 fib
add name=to-ISP2 fib
```
- `fib` = this table is used for **forwarding** packets.

### Step 2 — Address list of networks that must NOT be load-balanced
```
/ip firewall address-list
add list=Connected-Nets address=192.168.10.0/24 comment="LAN"
add list=Connected-Nets address=203.0.113.0/30 comment="ISP1 WAN subnet"
add list=Connected-Nets address=198.51.100.0/30 comment="ISP2 WAN subnet"
```
- Traffic **to** these networks must use the **main** table (connected routes live only there). Otherwise LAN-to-LAN or LAN-to-router traffic would be sent to an ISP.

### Step 3 — Mangle rules (prerouting + output)
```
/ip firewall mangle
add chain=prerouting in-interface=LAN-Bridge dst-address-list=Connected-Nets action=accept comment="1 Bypass local networks"
add chain=prerouting in-interface=ether1 connection-mark=no-mark action=mark-connection new-connection-mark=ISP1-conn passthrough=yes comment="2 Incoming via ISP1"
add chain=prerouting in-interface=ether2 connection-mark=no-mark action=mark-connection new-connection-mark=ISP2-conn passthrough=yes comment="3 Incoming via ISP2"
add chain=prerouting in-interface=LAN-Bridge dst-address-type=!local connection-mark=no-mark per-connection-classifier=both-addresses:2/0 action=mark-connection new-connection-mark=ISP1-conn passthrough=yes comment="4 PCC group 0 to ISP1"
add chain=prerouting in-interface=LAN-Bridge dst-address-type=!local connection-mark=no-mark per-connection-classifier=both-addresses:2/1 action=mark-connection new-connection-mark=ISP2-conn passthrough=yes comment="5 PCC group 1 to ISP2"
add chain=prerouting in-interface=LAN-Bridge connection-mark=ISP1-conn action=mark-routing new-routing-mark=to-ISP1 passthrough=no comment="6 Route ISP1 connections"
add chain=prerouting in-interface=LAN-Bridge connection-mark=ISP2-conn action=mark-routing new-routing-mark=to-ISP2 passthrough=no comment="7 Route ISP2 connections"
add chain=output connection-mark=ISP1-conn action=mark-routing new-routing-mark=to-ISP1 passthrough=no comment="8 Router replies via ISP1"
add chain=output connection-mark=ISP2-conn action=mark-routing new-routing-mark=to-ISP2 passthrough=no comment="9 Router replies via ISP2"
```

| # | Rule | Why |
|---|---|---|
| 1 | Accept LAN traffic to `Connected-Nets` | Local traffic stays in the main table; `accept` stops mangle processing for it. Limited to `in-interface=LAN-Bridge` so connections arriving on a WAN IP still reach rules 2–3. |
| 2–3 | Mark connections that **arrive** on a WAN | A connection started from the internet (port forward, VPN, Winbox) must reply via the **same** ISP |
| 4–5 | **PCC** on new LAN connections | Splits users' connections into 2 groups → ISP1 / ISP2 |
| 6–7 | Connection-mark → routing-mark (LAN side) | Every packet of the connection uses the chosen table |
| 8–9 | Same for the **output** chain | The router's own replies (to rules 2–3 connections) leave via the correct ISP |

Rules 6–7 also route the **LAN-side replies** of port-forwarded connections (marked by rules 2–3) back out the WAN they came in on.

### Step 4 — Routes in each table (with failover)
```
/ip route
add dst-address=0.0.0.0/0 gateway=203.0.113.1 routing-table=to-ISP1 check-gateway=ping distance=1 comment="ISP1 table: ISP1"
add dst-address=0.0.0.0/0 gateway=198.51.100.1 routing-table=to-ISP1 distance=2 comment="ISP1 table: backup ISP2"
add dst-address=0.0.0.0/0 gateway=198.51.100.1 routing-table=to-ISP2 check-gateway=ping distance=1 comment="ISP2 table: ISP2"
add dst-address=0.0.0.0/0 gateway=203.0.113.1 routing-table=to-ISP2 distance=2 comment="ISP2 table: backup ISP1"
add dst-address=0.0.0.0/0 gateway=203.0.113.1 check-gateway=ping distance=1 comment="Main: ISP1"
add dst-address=0.0.0.0/0 gateway=198.51.100.1 check-gateway=ping distance=2 comment="Main: ISP2"
```
- Each table has its **own ISP first** and the **other ISP as backup**. If ISP1 fails, connections marked `to-ISP1` use ISP2.
- The **main** table serves the router's own traffic and anything not marked.
- For upstream failure detection, combine with the **recursive** method from [`Dual-ISP-Failover`](../../07-Load-Balancing-HA/Dual-ISP-Failover/).

### Step 5 — NAT for each ISP
```
/ip firewall nat
add chain=srcnat out-interface=ether1 action=masquerade comment="NAT ISP1"
add chain=srcnat out-interface=ether2 action=masquerade comment="NAT ISP2"
```

### Step 6 — FastTrack
If the default FastTrack rule exists, disable it (or restrict it):
```
/ip firewall filter
disable [find action=fasttrack-connection]
```
Alternative: keep FastTrack only for `connection-mark=no-mark` traffic (local traffic).

Full config: [`configs/pcc-load-balancing.rsc`](configs/pcc-load-balancing.rsc)

---

## 4. Verification

```
/ip firewall mangle print stats             # counters increase on rules 4-7
/ip firewall connection print where connection-mark=ISP1-conn count-only
/ip firewall connection print where connection-mark=ISP2-conn count-only
/ip route print where routing-table=to-ISP1
/ip route print where routing-table=to-ISP2
/interface monitor-traffic ether1,ether2    # both WANs carry traffic
```

From several LAN PCs, open a "what is my IP" website: different PCs should show **different public IPs** (ISP1 or ISP2).

**Failover test:** unplug ether1 → `to-ISP1` table switches to its distance-2 route via ISP2; all users stay online.

---

## 5. Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| All traffic on one ISP | FastTrack still on; PCC rules not matching | Disable FastTrack; check `in-interface` and counters |
| Users cannot reach the router or other LAN hosts | No local bypass | Rule 1 with `Connected-Nets` at the top |
| Port forwarding works only on one ISP | Replies leave via the wrong ISP | Rules 2–3 (mark by in-interface) + 6–9 |
| Banking / login sites log users out | Classifier too fine (`both-addresses-and-ports`) | Use `src-address` or `both-addresses` |
| Internet down when one ISP fails | No backup route inside each table | Distance-2 backup routes in `to-ISP1` / `to-ISP2` |
| Speed not doubled for one download | PCC balances **connections**, not one single connection | Expected; total throughput increases with many connections |

---

## 6. Notes

- PCC balances **connections**, not bandwidth. With unequal links (for example 100 Mbps + 50 Mbps), use 3 groups: `:3/0`, `:3/1` → ISP1 and `:3/2` → ISP2.
- Mangle is also used for **QoS** (packet-marks + queues), **MSS clamping**, and **DSCP** marking.
- Keep mangle rule counts low on small routers; every packet passes through prerouting.
