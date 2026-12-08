# PCC load balancing with mangle prerouting (reference, RouterOS v7). Documentation values only.
#
/routing table
add name=to-ISP1 fib
add name=to-ISP2 fib
/ip firewall address-list
add list=Connected-Nets address=192.168.10.0/24 comment="LAN"
add list=Connected-Nets address=203.0.113.0/30 comment="ISP1 WAN subnet"
add list=Connected-Nets address=198.51.100.0/30 comment="ISP2 WAN subnet"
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
/ip route
add dst-address=0.0.0.0/0 gateway=203.0.113.1 routing-table=to-ISP1 check-gateway=ping distance=1 comment="ISP1 table: ISP1"
add dst-address=0.0.0.0/0 gateway=198.51.100.1 routing-table=to-ISP1 distance=2 comment="ISP1 table: backup ISP2"
add dst-address=0.0.0.0/0 gateway=198.51.100.1 routing-table=to-ISP2 check-gateway=ping distance=1 comment="ISP2 table: ISP2"
add dst-address=0.0.0.0/0 gateway=203.0.113.1 routing-table=to-ISP2 distance=2 comment="ISP2 table: backup ISP1"
add dst-address=0.0.0.0/0 gateway=203.0.113.1 check-gateway=ping distance=1 comment="Main: ISP1"
add dst-address=0.0.0.0/0 gateway=198.51.100.1 check-gateway=ping distance=2 comment="Main: ISP2"
/ip firewall nat
add chain=srcnat out-interface=ether1 action=masquerade comment="NAT ISP1"
add chain=srcnat out-interface=ether2 action=masquerade comment="NAT ISP2"
