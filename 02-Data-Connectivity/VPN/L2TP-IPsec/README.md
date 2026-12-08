# L2TP/IPsec Remote Access VPN (MikroTik Server)

Let remote users (laptops, phones) connect securely to the office network from anywhere, using the **built-in VPN client** of Windows, macOS, Android or iOS. No extra software is needed.

> **Status: reference configuration (not lab-tested yet).**
> Written for **RouterOS v7**. All IPs are documentation values. Usernames, passwords and the IPsec secret are placeholders.

---

## 1. Basic Concepts (Simple English)

### Site-to-site vs remote access
- **Site-to-site VPN:** router ↔ router, connects two whole networks (see `IPsec-Site-to-Site`).
- **Remote access VPN:** one user device ↔ router. Each user logs in with a username and password.

### What is L2TP?
**L2TP (Layer 2 Tunneling Protocol)** builds a tunnel and carries a **PPP session** inside it. PPP gives the user an IP address, DNS and a login (username/password).
**L2TP alone has no encryption.** That is why it is combined with **IPsec**.

### How L2TP/IPsec works (order of events)

1. The client starts **IPsec (IKEv1)** with the server on **UDP 500** (and **UDP 4500** if NAT is in the path).
2. Both sides authenticate the **machine** with the **IPsec pre-shared key** (shared by all users).
3. An IPsec **transport-mode** SA is created. From now on, everything is encrypted.
4. Inside IPsec, the client opens **L2TP** on **UDP 1701**.
5. Inside L2TP, **PPP** authenticates the **user** with **username + password** (MS-CHAPv2).
6. The server gives the client an IP from the VPN pool. The user can now reach the office LAN.

So there are **two logins**: the IPsec secret (device level) and the PPP username/password (user level).

### Ports and protocols

| Port / protocol | Used for |
|---|---|
| UDP 500 | IKE (IPsec key exchange) |
| UDP 4500 | IKE + ESP when NAT is in the path (NAT-T) |
| IP protocol 50 (ESP) | Encrypted data when there is no NAT |
| UDP 1701 | L2TP. Must be allowed **only inside IPsec**, never in clear text. |

### Key terms

| Term | Meaning |
|---|---|
| **PPP** | Point-to-Point Protocol. Handles login, IP assignment and DNS for the user. |
| **PPP profile** | Template for users: local/remote IP, DNS, encryption. |
| **PPP secret** | One user account (username, password, service, profile). |
| **IP pool** | Range of addresses given to VPN users. |
| **MS-CHAPv2** | Password authentication method used by built-in clients. |
| **MSS clamping** | Lower the TCP segment size so packets fit inside the tunnel without fragmentation. |
| **Proxy ARP** | Router answers ARP for VPN users so they look like they are on the LAN. Needed only if the VPN pool is **inside** the LAN subnet. |

---

## 2. Topology

```
   Remote user (Windows / Android / iOS)
   gets 10.50.50.x
           |
       internet
           |
   WAN 203.0.113.10  [ Office MikroTik ]  LAN 192.168.10.1/24
                       L2TP server               |
                       VPN gateway 10.50.50.1    Office LAN 192.168.10.0/24
```

| Item | Value |
|---|---|
| Server public IP | 203.0.113.10 |
| Office LAN | 192.168.10.0/24 |
| VPN gateway (server side) | 10.50.50.1 |
| VPN client pool | 10.50.50.10 – 10.50.50.100 |
| DNS for VPN users | 192.168.10.1 (the router) |
| User auth | MS-CHAPv2 |
| Device auth | IPsec pre-shared key |

A **separate subnet** for VPN users (10.50.50.0/24) is cleaner than putting them inside the LAN: no proxy ARP is needed and firewall rules are easy to write.

---

## 3. Step-by-Step Configuration

> ⚠️ Turn on **Safe Mode** before changing firewall rules.

### Step 1 — IP pool for VPN users
```
/ip pool
add name=L2TP-POOL ranges=10.50.50.10-10.50.50.100
```

### Step 2 — PPP profile
```
/ppp profile
add name=L2TP-Profile local-address=10.50.50.1 remote-address=L2TP-POOL dns-server=192.168.10.1 use-encryption=required change-tcp-mss=yes only-one=yes
```
- `local-address` = router's IP inside the tunnel.
- `remote-address` = pool for clients.
- `change-tcp-mss=yes` = automatic MSS clamping, avoids "some websites do not load" problems.
- `only-one=yes` = one active session per username.

### Step 3 — Enable the L2TP server with IPsec required
```
/interface l2tp-server server
set enabled=yes default-profile=L2TP-Profile authentication=mschap2 use-ipsec=required ipsec-secret="<IPSEC_PSK>"
```
- `use-ipsec=required` = clients **without** IPsec are rejected. Never use L2TP without IPsec on the internet.
- RouterOS creates the needed IPsec peer and policy template **dynamically** when this is enabled.
- `authentication=mschap2` only. Do not allow PAP or CHAP (weaker).

### Step 4 — User accounts
```
/ppp secret
add name=vpnuser1 password="<STRONG_PASSWORD>" service=l2tp profile=L2TP-Profile
add name=vpnuser2 password="<STRONG_PASSWORD>" service=l2tp profile=L2TP-Profile
```
To give one user a fixed IP, add `remote-address=10.50.50.200` to that secret (outside the pool).

### Step 5 — Firewall (input)
```
/ip firewall filter
add chain=input protocol=udp dst-port=500,4500 action=accept comment="L2TP/IPsec IKE" place-before=0
add chain=input protocol=ipsec-esp action=accept comment="L2TP/IPsec ESP" place-before=0
add chain=input protocol=udp dst-port=1701 ipsec-policy=in,ipsec action=accept comment="L2TP only inside IPsec" place-before=0
```
- The L2TP rule uses `ipsec-policy=in,ipsec`, so **plain L2TP** (without encryption) from the internet is dropped by the final drop rule.

### Step 6 — Firewall (forward) and NAT
```
/ip firewall filter
add chain=forward src-address=10.50.50.0/24 dst-address=192.168.10.0/24 action=accept comment="VPN users to LAN" place-before=0
/ip firewall nat
add chain=srcnat src-address=10.50.50.0/24 out-interface=ether1 action=masquerade comment="VPN users to internet"
```
- If VPN users should **only** reach the LAN (not the internet), skip the NAT rule and configure clients with **split tunneling** (Windows: untick "Use default gateway on remote network").

Full config: [`configs/l2tp-ipsec-server.rsc`](configs/l2tp-ipsec-server.rsc)

---

## 4. Client Setup (Windows example)

1. Settings → Network & Internet → VPN → **Add VPN**
2. VPN provider: **Windows (built-in)**
3. Server: `203.0.113.10`
4. VPN type: **L2TP/IPsec with pre-shared key**, key: `<IPSEC_PSK>`
5. Sign-in: **User name and password** → `vpnuser1` / password

**If the server is behind NAT** (the router's WAN has a private IP), Windows blocks L2TP/IPsec by default. Fix on the client (requires reboot):
```
reg add HKLM\SYSTEM\CurrentControlSet\Services\PolicyAgent /v AssumeUDPEncapsulationContextOnSendRule /t REG_DWORD /d 2 /f
```

---

## 5. Verification

```
/ppp active print                        # connected users and their VPN IP
/interface l2tp-server print             # dynamic <l2tp-vpnuser1> interface per user
/ip ipsec active-peers print             # one peer per connected client
/ip ipsec installed-sa print
/log print where topics~"l2tp|ipsec|ppp"
```

| Check | Good result |
|---|---|
| `/ppp active` | user listed with address 10.50.50.x |
| IPsec active peers | client public IP, state established |
| From client | `ping 192.168.10.1` works |

---

## 6. Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| Client error 789 (Windows) | IPsec failed: wrong PSK or UDP 500/4500 blocked | Check secret and firewall |
| Client error 691 | Wrong username/password or wrong service | Check `/ppp secret`, `service=l2tp` |
| Connects, but no LAN access | Forward rule missing or LAN devices have no route back | Add forward accept; VPN subnet must route via this router |
| Works at home, fails on mobile data | Carrier NAT, NAT-T needed | Allow UDP 4500; apply Windows registry fix if server is behind NAT |
| Web pages partly load | MTU/MSS | `change-tcp-mss=yes` in profile |
| Only one user can connect from same office | Several clients behind one NAT IP (L2TP/IPsec limitation) | Use IKEv2 or WireGuard for that case |

---

## 7. Security Notes

- L2TP/IPsec uses **IKEv1** and a **shared PSK for everyone**. If the PSK leaks, rotate it for all users.
- For new deployments, **IKEv2 (certificates)** or **WireGuard** is stronger and simpler. L2TP/IPsec is still common because every OS has a built-in client.
- Use **strong, unique passwords** per user; remove accounts of people who leave.
- Add brute-force protection for UDP 500 if attacks are seen in logs.
- Never commit PSKs, passwords or real IPs.
