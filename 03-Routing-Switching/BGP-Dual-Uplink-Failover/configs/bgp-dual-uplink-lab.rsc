# BGP Dual Uplink Failover - Lab Config (sanitized)
# RouterOS 7.12.1 | model = RB750Gr3 (hEX)
# Documentation values only: RFC 5737 IPs, RFC 5398 / private ASNs.
# Serial number, software ID and user accounts removed.
#
/interface bridge
add name=LAN-Bridge
add name=Loopback
/interface ethernet
set [ find default-name=ether1 ] comment="Primary Uplink"
set [ find default-name=ether2 ] comment="Secondary Uplink"
set [ find default-name=ether3 ] comment=LAN
/ip pool
add name=LAN-POOL ranges=192.168.10.20-192.168.10.254
/ip dhcp-server
add address-pool=LAN-POOL interface=LAN-Bridge name=LAN-DHCP
/routing bgp template
add as=65010 disabled=no name=rakibul_lab router-id=203.0.113.1
/interface bridge port
add bridge=LAN-Bridge interface=ether3
add bridge=LAN-Bridge interface=ether4
add bridge=LAN-Bridge interface=ether5
/ip neighbor discovery-settings
set discover-interface-list=!dynamic
/ip address
add address=192.168.10.1/24 comment="Private IP Prefix" interface=LAN-Bridge network=192.168.10.0
add address=10.10.10.2/30 comment="Primary P2P IP" interface=ether1 network=10.10.10.0
add address=10.10.20.2/30 comment="Secondary P2P IP" interface=ether2 network=10.10.20.0
add address=203.0.113.1/30 comment="Public IP Prefix" interface=Loopback network=203.0.113.0
/ip dhcp-server network
add address=192.168.10.0/24 dns-server=192.0.2.53,192.0.2.54 gateway=192.168.10.1
/ip firewall address-list
add address=203.0.113.0/30 list=Rakibul_Lab_BGP_Network
add address=192.0.2.0/24 list=allowed_to_router
add address=198.51.100.0/25 list=allowed_to_router
add address=198.51.100.128/25 list=allowed_to_router
add address=192.168.0.0/16 list=allowed_to_router
add address=172.16.0.0/12 list=allowed_to_router
add address=10.0.0.0/8 list=allowed_to_router
add address=192.0.2.0/24 list=Remote_Management
add address=198.51.100.0/25 list=Remote_Management
add address=198.51.100.128/25 list=Remote_Management
add address=192.168.0.0/16 list=Remote_Management
add address=172.16.0.0/12 list=Remote_Management
add address=10.0.0.0/8 list=Remote_Management
/ip firewall filter
# --- Input: base ---
add action=accept chain=input comment="Accept established" connection-state=established,related,untracked
add action=drop chain=input comment="Drop invalid" connection-state=invalid
add action=accept chain=input comment=BGP-PRI dst-port=179 protocol=tcp src-address=10.10.10.1
add action=accept chain=input comment=BGP-SEC dst-port=179 protocol=tcp src-address=10.10.20.1
add action=accept chain=input comment=ICMP protocol=icmp
add action=drop chain=input comment="Drop port scanners" src-address-list="port scanners"
add action=drop chain=input comment="Drop DNS from uplink" dst-port=53 in-interface=ether1 protocol=udp
add action=drop chain=input comment="Drop non-mgmt" dst-port=21,22,23,80,443,8291,8292 protocol=tcp src-address-list=!Remote_Management
add action=drop chain=input comment="Drop blacklist" dst-port=21,22,23,80,443,8291,8292 protocol=tcp src-address=!192.0.2.10 src-address-list=blacklist
# --- Input: brute-force staging (stage1 -> stage10 -> blacklist 1d) ---
add action=add-src-to-address-list address-list=blacklist address-list-timeout=1d chain=input connection-state=new dst-port=21,22,23,80,443,8291,8292 protocol=tcp src-address=!192.0.2.10 src-address-list=stage10
add action=add-src-to-address-list address-list=stage10 address-list-timeout=1m chain=input connection-state=new dst-port=21,22,23,80,443,8291,8292 protocol=tcp src-address-list=stage9
add action=add-src-to-address-list address-list=stage9 address-list-timeout=1m chain=input connection-state=new dst-port=21,22,23,80,443,8291,8292 protocol=tcp src-address-list=stage8
add action=add-src-to-address-list address-list=stage8 address-list-timeout=1m chain=input connection-state=new dst-port=21,22,23,80,443,8291,8292 protocol=tcp src-address-list=stage7
add action=add-src-to-address-list address-list=stage7 address-list-timeout=1m chain=input connection-state=new dst-port=21,22,23,80,443,8291,8292 protocol=tcp src-address-list=stage6
add action=add-src-to-address-list address-list=stage6 address-list-timeout=1m chain=input connection-state=new dst-port=21,22,23,80,443,8291,8292 protocol=tcp src-address-list=stage5
add action=add-src-to-address-list address-list=stage5 address-list-timeout=1m chain=input connection-state=new dst-port=21,22,23,80,443,8291,8292 protocol=tcp src-address-list=stage4
add action=add-src-to-address-list address-list=stage4 address-list-timeout=1m chain=input connection-state=new dst-port=21,22,23,80,443,8291,8292 protocol=tcp src-address-list=stage3
add action=add-src-to-address-list address-list=stage3 address-list-timeout=1m chain=input connection-state=new dst-port=21,22,23,80,443,8291,8292 protocol=tcp src-address-list=stage2
add action=add-src-to-address-list address-list=stage2 address-list-timeout=1m chain=input connection-state=new dst-port=21,22,23,80,443,8291,8292 protocol=tcp src-address-list=stage1
add action=add-src-to-address-list address-list=stage1 address-list-timeout=1m chain=input connection-state=new dst-port=21,22,23,80,443,8291,8292 protocol=tcp
# --- Input: scan detection, tarpit, allow lists, final drop ---
add action=add-src-to-address-list address-list="port scanners" address-list-timeout=2w chain=input comment="Port scanners to list" protocol=tcp psd=21,3s,3,1
add action=add-src-to-address-list address-list="port scanners" address-list-timeout=2w chain=input comment="NMAP FIN Stealth scan" protocol=tcp tcp-flags=fin,!syn,!rst,!psh,!ack,!urg
add action=add-src-to-address-list address-list="port scanners" address-list-timeout=2w chain=input comment="SYN/FIN scan" protocol=tcp tcp-flags=fin,syn
add action=add-src-to-address-list address-list="port scanners" address-list-timeout=2w chain=input comment="SYN/RST scan" protocol=tcp tcp-flags=syn,rst
add action=add-src-to-address-list address-list="port scanners" address-list-timeout=2w chain=input comment="FIN/PSH/URG scan" protocol=tcp tcp-flags=fin,psh,urg,!syn,!rst,!ack
add action=add-src-to-address-list address-list="port scanners" address-list-timeout=2w chain=input comment="ALL/ALL scan" protocol=tcp tcp-flags=fin,syn,rst,psh,ack,urg
add action=add-src-to-address-list address-list="port scanners" address-list-timeout=2w chain=input comment="NMAP NULL scan" protocol=tcp tcp-flags=!fin,!syn,!rst,!psh,!ack,!urg
add action=tarpit chain=input comment="DoS tarpit" connection-limit=3,32 protocol=tcp src-address-list=ddos-attackers
add action=accept chain=input comment=ACL_Allowed src-address-list=allowed_to_router
add action=accept chain=input comment=LAN in-interface=LAN-Bridge
add action=drop chain=input comment="final drop"
# --- Forward: DDoS and SYN flood ---
add action=jump chain=forward comment="DDoS detect" connection-state=new jump-target=detect-ddos
add action=return chain=detect-ddos dst-limit=32,32,src-and-dst-addresses/10s
add action=add-dst-to-address-list address-list=ddos-targets address-list-timeout=10m chain=detect-ddos
add action=add-src-to-address-list address-list=ddos-attackers address-list-timeout=10m chain=detect-ddos
add action=drop chain=forward connection-state=new dst-address-list=ddos-targets src-address-list=ddos-attackers
add action=jump chain=forward comment="SYN Flood protect" connection-state=new jump-target=SYN-Protect protocol=tcp tcp-flags=syn
add action=accept chain=SYN-Protect connection-state=new limit=400,5 protocol=tcp tcp-flags=syn
add action=drop chain=SYN-Protect connection-state=new protocol=tcp tcp-flags=syn
/ip firewall nat
add action=src-nat chain=srcnat comment="LAN to Public NAT" out-interface=!LAN-Bridge src-address=192.168.10.0/24 to-addresses=203.0.113.1
/ip service
set telnet disabled=yes
set ftp disabled=yes
set www port=8292
set ssh disabled=yes
set api disabled=yes
set api-ssl disabled=yes
/routing bgp connection
add as=65010 disabled=no input.filter=Rakibul_Lab_Primary_IN local.address=10.10.10.2 .role=ebgp name=Rakibul_Lab_Primary_Peer output.filter-chain=Rakibul_Lab_Primary_OUT .network=Rakibul_Lab_BGP_Network remote.address=10.10.10.1/32 .as=64500 router-id=203.0.113.1 routing-table=main templates=rakibul_lab use-bfd=no
add as=65010 disabled=no hold-time=3m input.filter=Rakibul_Lab_Secondary_IN local.address=10.10.20.2 .role=ebgp name=Rakibul_Lab_Secondary_Peer output.filter-chain=Rakibul_Lab_Secondary_OUT .network=Rakibul_Lab_BGP_Network remote.address=10.10.20.1/32 .as=64500 router-id=203.0.113.1 routing-table=main templates=rakibul_lab
/routing filter rule
add chain=Rakibul_Lab_Primary_IN rule="if (dst == 0.0.0.0/0) { set bgp-local-pref 200; accept; }"
add chain=Rakibul_Lab_Primary_IN rule="reject;"
add chain=Rakibul_Lab_Primary_OUT rule="if (dst == 203.0.113.0/30) { accept; }"
add chain=Rakibul_Lab_Primary_OUT rule="reject;"
add chain=Rakibul_Lab_Secondary_IN rule="if (dst == 0.0.0.0/0) { accept; }"
add chain=Rakibul_Lab_Secondary_IN rule="reject;"
add chain=Rakibul_Lab_Secondary_OUT rule="if (dst == 203.0.113.0/30) { accept; }"
add chain=Rakibul_Lab_Secondary_OUT rule="reject;"
/system clock
set time-zone-name=Asia/Dhaka
/system identity
set name=BGP-LAB
/system ntp client
set enabled=yes
/system ntp client servers
add address=192.0.2.123
