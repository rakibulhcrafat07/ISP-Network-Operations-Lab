# SMTP Load Balancing (Inbound Mail to Two Mail Servers)

Spread **incoming email (SMTP, TCP 25)** across **two mail servers** (for example Zimbra / Carbonio MTAs), and keep mail flowing if one server goes down.

Two methods are shown:
1. **DNS MX records** — the standard way, needs two public IPs.
2. **MikroTik dst-nat** — one public IP, the router splits connections and fails over with **Netwatch**.

> **Status: reference configuration (not lab-tested yet).**
> Written for **RouterOS v7.4+** (Netwatch `tcp-conn` probe). Domain `example.com` and all IPs are documentation values.

---

## 1. Basic Concepts (Simple English)

### How email arrives
1. A sender's mail server wants to send to `user@example.com`.
2. It asks DNS for the **MX record** of `example.com`.
3. MX says which host(s) accept mail, each with a **priority (preference)** number. **Lower number = tried first.**
4. The sender connects to that host on **TCP 25 (SMTP)** and delivers the message.
5. If that host does not answer, the sender **retries** the next MX, or later (mail is queued, not lost, usually for up to several days).

### Ports

| Port | Use |
|---|---|
| **25** | SMTP server-to-server (inbound mail) |
| 587 | Submission (users sending mail, with login + STARTTLS) |
| 465 | SMTPS (submission over implicit TLS) |

This page balances **port 25** (inbound). Ports 587/465 are user logins and are usually balanced by the mail platform itself.

### Load balancing vs failover

| MX setup | Behaviour |
|---|---|
| Two MX with **same** priority (10, 10) | Senders pick randomly → **load balancing** |
| Two MX with **different** priority (10, 20) | Always the first; second only if first fails → **failover** |

### dst-nat and nth
- **dst-nat** changes the **destination IP** of incoming packets, for example public IP → internal mail server. (Port forwarding.)
- **nth** matches **every Nth** packet. `nth=2,1` matches 1 of every 2. Used on **new connections only**, it splits connections roughly 50/50.
- NAT rules see only the **first packet** of each connection; the rest of the connection follows automatically (connection tracking). So one SMTP session always stays on one server.

### Netwatch
**Netwatch** checks a host regularly. With `type=tcp-conn` it tries to open a TCP connection (here to port 25). If it fails, it runs a **down-script**; when it works again, an **up-script**. We use it to **disable/enable** the NAT rules of a dead server.

---

## 2. Method 1 — DNS MX Records (recommended)

Each mail server has its **own public IP**.

```
example.com.        IN MX 10 mx1.example.com.
example.com.        IN MX 10 mx2.example.com.
mx1.example.com.    IN A  203.0.113.21
mx2.example.com.    IN A  203.0.113.22
```

- Same priority (10/10) → senders spread load between both.
- If mx1 is down, senders retry mx2 automatically. **No router logic needed.**
- Set **PTR (reverse DNS)** for each public IP to match its hostname, and include both IPs in **SPF**. Otherwise outbound mail may be marked as spam.

On the MikroTik, each public IP is simply forwarded to its server:
```
/ip firewall nat
add chain=dstnat dst-address=203.0.113.21 protocol=tcp dst-port=25 action=dst-nat to-addresses=192.168.10.21 comment="MX1 SMTP"
add chain=dstnat dst-address=203.0.113.22 protocol=tcp dst-port=25 action=dst-nat to-addresses=192.168.10.22 comment="MX2 SMTP"
```

---

## 3. Method 2 — One Public IP, MikroTik Splits the Load

Use this when there is **only one public IP** (`203.0.113.10`).

### Topology
```
                  Internet senders
                         |
              TCP 25 to 203.0.113.10
                         |
               [ MikroTik edge router ]
                ether1 WAN 203.0.113.10
                LAN 192.168.10.1/24
                  /                \
     MX1 192.168.10.21        MX2 192.168.10.22
     (Zimbra/Carbonio MTA)    (Zimbra/Carbonio MTA)
```

| Item | Value |
|---|---|
| Public IP | 203.0.113.10 |
| MX record | `example.com. MX 10 mail.example.com.` → 203.0.113.10 |
| Mail server 1 | 192.168.10.21 |
| Mail server 2 | 192.168.10.22 |

### Step 1 — dst-nat rules (order matters)
```
/ip firewall nat
add chain=dstnat dst-address=203.0.113.10 protocol=tcp dst-port=25 connection-state=new nth=2,1 action=dst-nat to-addresses=192.168.10.21 comment="SMTP-MX1-nth"
add chain=dstnat dst-address=203.0.113.10 protocol=tcp dst-port=25 action=dst-nat to-addresses=192.168.10.22 comment="SMTP-MX2"
add chain=dstnat dst-address=203.0.113.10 protocol=tcp dst-port=25 action=dst-nat to-addresses=192.168.10.21 comment="SMTP-MX1-fallback"
```

How the three rules work together:

| Situation | Rule 1 (MX1, every 2nd) | Rule 2 (MX2, catch-all) | Rule 3 (MX1, fallback) | Result |
|---|---|---|---|---|
| Both servers up | enabled | enabled | enabled (never reached) | ~50% MX1, ~50% MX2 |
| MX1 down | **disabled** | enabled | **disabled** | 100% MX2 |
| MX2 down | enabled | **disabled** | enabled | 100% MX1 |

### Step 2 — Netwatch health checks
```
/tool netwatch
add host=192.168.10.21 type=tcp-conn port=25 interval=10s comment="MX1 health" \
    down-script="/ip firewall nat disable [find comment~\"SMTP-MX1\"]; :log warning \"MX1 SMTP DOWN\"" \
    up-script="/ip firewall nat enable [find comment~\"SMTP-MX1\"]; :log info \"MX1 SMTP UP\""
add host=192.168.10.22 type=tcp-conn port=25 interval=10s comment="MX2 health" \
    down-script="/ip firewall nat disable [find comment=\"SMTP-MX2\"]; :log warning \"MX2 SMTP DOWN\"" \
    up-script="/ip firewall nat enable [find comment=\"SMTP-MX2\"]; :log info \"MX2 SMTP UP\""
```
- `comment~"SMTP-MX1"` (regex match) disables **both** MX1 rules at once.
- `type=tcp-conn port=25` checks that the **SMTP service** answers, not just that the server pings.

### Step 3 — Firewall forward
```
/ip firewall filter
add chain=forward connection-nat-state=dstnat protocol=tcp dst-port=25 action=accept comment="Allow port-forwarded SMTP" place-before=0
```

### Step 4 — Outbound mail uses the same public IP
```
/ip firewall nat
add chain=srcnat src-address=192.168.10.21 out-interface=ether1 action=src-nat to-addresses=203.0.113.10 comment="MX1 outbound"
add chain=srcnat src-address=192.168.10.22 out-interface=ether1 action=src-nat to-addresses=203.0.113.10 comment="MX2 outbound"
```
- Outbound mail must leave from the IP that has the matching **PTR** and is listed in **SPF**.
- Put these **above** the general masquerade rule.

Full config: [`configs/smtp-load-balancing.rsc`](configs/smtp-load-balancing.rsc)

---

## 4. Verification

```
/ip firewall nat print stats where comment~"SMTP"      # packet counters on each rule
/tool netwatch print                                     # status up/down per server
/ip firewall connection print where dst-address~":25"   # which server each session went to
/log print where message~"SMTP"
```

From outside:
```
telnet 203.0.113.10 25        # should show the banner of MX1 or MX2
```
Repeat a few times; banners should alternate between servers.

**Failover test:** stop the MTA on MX1 → after one Netwatch interval, `SMTP-MX1-*` rules become disabled and all new sessions go to MX2.

---

## 5. Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| All connections go to one server | `nth` rule placed after the catch-all | Rule order: MX1-nth, MX2, MX1-fallback |
| Mail rejected as spam by others | Outbound IP has no PTR or not in SPF | srcnat outbound to the PTR/SPF IP |
| Internal users get no mail via public IP | Hairpin NAT missing | Use internal DNS (split DNS) or add hairpin NAT |
| Netwatch never changes state | RouterOS older than 7.4 (no `tcp-conn`) | Upgrade, or use `type=simple` (ping only) |
| Both servers deliver, but mailboxes are on one server | Both MTAs must be able to deliver to the mailbox store | In Zimbra/Carbonio multi-server, MTAs forward to the correct mailbox server |

---

## 6. Notes

- **MX records are the cleanest solution.** The router method is for single-IP sites.
- Never forward port 25 to a server that is not a hardened mail server (open relay risk).
- Rate-limit or use RBL/anti-spam on the mail servers; the router only distributes connections.
