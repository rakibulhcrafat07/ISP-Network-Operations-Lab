# Dual ISP Failover (Static Routes, Recursive Check)

One office router, **two internet providers**. All traffic uses **ISP1**. If ISP1 **really** stops working, traffic moves to **ISP2** automatically, and comes back when ISP1 recovers.

This is the static-route version, used when the ISPs give normal internet (no BGP). For the BGP version see [`03-Routing-Switching/BGP-Dual-Uplink-Failover`](../../03-Routing-Switching/BGP-Dual-Uplink-Failover/).

> **Status: reference configuration (not lab-tested yet).**
> Written for **RouterOS v7**. WAN IPs are documentation values. `8.8.8.8` and `1.1.1.1` are public DNS servers used only as health-check targets.

---

## 1. Basic Concepts (Simple English)

### Failover vs load balancing

| | Failover | Load balancing |
|---|---|---|
| Normal state | One link carries all traffic, the other waits | Both links carry traffic at the same time |
| When one fails | Traffic moves to the backup | Traffic moves to the remaining link |
| Complexity | Simple | More complex (mangle, PCC) |

This folder = **failover**. For load balancing see `12-Tunneling-Traffic-Engineering/Mangle-PCC-Load-Balancing`.

### Distance
Two default routes can exist at the same time. The router uses the one with the **lowest distance**. ISP1 = distance 1, ISP2 = distance 2. If the distance-1 route becomes **inactive**, the distance-2 route takes over.

### The problem with simple `check-gateway`
`check-gateway=ping` pings the **ISP gateway** (the next hop). But many failures happen **behind** the gateway: the ISP's upstream is down, while its gateway still answers ping. The router thinks ISP1 is fine and users have no internet.

### The solution: recursive routing
Instead of checking the gateway, we check a **real internet host far away** (for example 8.8.8.8) **through ISP1 only**:

1. Make a **host route**: `8.8.8.8/32` → ISP1 gateway. So 8.8.8.8 is always reached via ISP1.
2. Make the **default route** use `gateway=8.8.8.8` (a **recursive** gateway: the router looks up how to reach 8.8.8.8, finds ISP1) with `check-gateway=ping`.
3. The router pings 8.8.8.8 every 10 seconds. If **2 pings in a row fail**, the default route becomes inactive and ISP2 takes over.

### Scope and target-scope (why the numbers 10 and 11)
For a recursive route, RouterOS checks: the route that reaches the gateway must have a **scope** less than or equal to the recursive route's **target-scope**.
- Host route to 8.8.8.8: `scope=10`
- Default route via 8.8.8.8: `target-scope=11`

Because 10 ≤ 11, the default route can use the host route to resolve its gateway.

### Key terms

| Term | Meaning |
|---|---|
| **Default route** | `0.0.0.0/0`, used for all internet traffic |
| **Distance** | Route priority, lower wins |
| **check-gateway=ping** | Router pings the gateway every 10 s; route is inactive after 2 failed checks |
| **Recursive gateway** | A gateway that is not directly connected; the router resolves it through another route |
| **Host route** | A route to exactly one IP (`/32`) |
| **Blackhole route** | A route that silently discards matching traffic |
| **Masquerade** | src-nat to the out-interface's current IP |

---

## 2. Topology

```
            ISP1 (primary)                    ISP2 (backup)
          gateway 203.0.113.1              gateway 198.51.100.1
                 |                                  |
          ether1 203.0.113.2/30            ether2 198.51.100.2/30
              +----------------------------------------+
              |            Office MikroTik             |
              +----------------------------------------+
                         LAN-Bridge 192.168.10.1/24
                                    |
                               Office LAN
```

| Item | ISP1 | ISP2 |
|---|---|---|
| Interface | ether1 | ether2 |
| WAN IP | 203.0.113.2/30 | 198.51.100.2/30 |
| Gateway | 203.0.113.1 | 198.51.100.1 |
| Health-check host | 8.8.8.8 | 1.1.1.1 |
| Default route distance | 1 | 2 |

---

## 3. Step-by-Step Configuration

### Step 1 — WAN addresses and comments
```
/interface ethernet set [find default-name=ether1] comment="ISP1 Primary"
/interface ethernet set [find default-name=ether2] comment="ISP2 Backup"
/ip address
add address=203.0.113.2/30 interface=ether1 comment="ISP1 WAN"
add address=198.51.100.2/30 interface=ether2 comment="ISP2 WAN"
```

### Step 2 — Host routes for the health-check targets
```
/ip route
add dst-address=8.8.8.8/32 gateway=203.0.113.1 scope=10 comment="Check host via ISP1"
add dst-address=1.1.1.1/32 gateway=198.51.100.1 scope=10 comment="Check host via ISP2"
```
- 8.8.8.8 is now **always** reached via ISP1, and 1.1.1.1 via ISP2.

### Step 3 — Recursive default routes
```
/ip route
add dst-address=0.0.0.0/0 gateway=8.8.8.8 target-scope=11 check-gateway=ping distance=1 comment="Default via ISP1 (recursive)"
add dst-address=0.0.0.0/0 gateway=1.1.1.1 target-scope=11 check-gateway=ping distance=2 comment="Default via ISP2 (recursive)"
```

### Step 4 — Stop the check host leaking through the other ISP
If ISP1's interface goes down, the host route `8.8.8.8 → ISP1` becomes inactive, and 8.8.8.8 could be reached via the ISP2 default route. Then the ISP1 default route might look "alive" again. A **blackhole** with a higher distance prevents this:
```
/ip route
add dst-address=8.8.8.8/32 blackhole distance=20 comment="Keep ISP1 check host off ISP2"
add dst-address=1.1.1.1/32 blackhole distance=20 comment="Keep ISP2 check host off ISP1"
```
- Normal: the distance-1 host route wins. ISP1 link down: the blackhole wins, so 8.8.8.8 is **unreachable**, not sent via ISP2.
- Side effect: LAN users cannot use 8.8.8.8 or 1.1.1.1 as DNS when the matching ISP is down. Use other DNS servers (for example 9.9.9.9) for users.

### Step 5 — NAT for both ISPs
```
/ip firewall nat
add chain=srcnat out-interface=ether1 action=masquerade comment="NAT ISP1"
add chain=srcnat out-interface=ether2 action=masquerade comment="NAT ISP2"
```
- One rule per WAN, so the source IP always matches the link that the packet leaves.
- If a WAN IP is static, `action=src-nat to-addresses=<WAN IP>` can be used instead.

### Step 6 (optional) — Faster failover with Netwatch
`check-gateway` needs about **20 seconds** (2 × 10 s). Netwatch can react faster or check more than one host, and can run scripts (send alerts):
```
/tool netwatch
add host=8.8.8.8 interval=5s timeout=1s comment="ISP1 health" \
    down-script=":log warning \"ISP1 DOWN\"" up-script=":log info \"ISP1 UP\""
```

Full config: [`configs/dual-isp-failover.rsc`](configs/dual-isp-failover.rsc)

---

## 4. Verification

```
/ip route print where dst-address=0.0.0.0/0
/ip route print where dst-address~"8.8.8.8|1.1.1.1"
/tool traceroute 9.9.9.9 count=1
/ping 8.8.8.8 count=3
```

| State | Expected |
|---|---|
| Both ISPs up | Default via 8.8.8.8 (ISP1) **active**; default via 1.1.1.1 (ISP2) standby |
| ISP1 upstream down (gateway still answers) | After ~20 s ISP1 default **inactive**, ISP2 default **active** |
| ISP1 cable unplugged | Same, blackhole route for 8.8.8.8 becomes active |
| ISP1 back | ISP1 default active again (distance 1), traffic returns |

**Failover test:** block 8.8.8.8 at the ISP1 side (or unplug ether1) and watch `/ip route print` and `/log print`.

---

## 5. Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Default via 8.8.8.8 shows "unreachable" from the start | Scope / target-scope wrong | Host route `scope=10`, default route `target-scope=11` |
| Failover never happens | `check-gateway` missing on the default route | Add `check-gateway=ping` to the recursive default routes |
| Failover flaps | One lost ping marks route down | Use Netwatch with more samples, or pick a more stable check host |
| ISP2 works but users get no internet after failover | NAT only for ether1 | Add masquerade for ether2 |
| Existing connections hang after failover | Old connections still bound to ISP1's NAT | Normal; new connections use ISP2. Optionally flush connections in a Netwatch script. |

---

## 6. Notes

- Use a **different check host per ISP**.
- Health checks are tiny (one ping per 10 s), but pick hosts that allow ICMP.
- Recursive failover protects against **upstream** failures, not just a dead cable.
- For both links active at the same time, use **PCC load balancing** instead.
