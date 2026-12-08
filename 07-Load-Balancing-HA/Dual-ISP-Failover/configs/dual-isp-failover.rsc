# Dual ISP failover with recursive routing (reference, RouterOS v7)
# Documentation WAN IPs. 8.8.8.8 / 1.1.1.1 are public DNS used only as health-check targets.
#
/interface ethernet
set [ find default-name=ether1 ] comment="ISP1 Primary"
set [ find default-name=ether2 ] comment="ISP2 Backup"
/ip address
add address=203.0.113.2/30 interface=ether1 comment="ISP1 WAN"
add address=198.51.100.2/30 interface=ether2 comment="ISP2 WAN"
/ip route
add dst-address=8.8.8.8/32 gateway=203.0.113.1 scope=10 comment="Check host via ISP1"
add dst-address=1.1.1.1/32 gateway=198.51.100.1 scope=10 comment="Check host via ISP2"
add dst-address=0.0.0.0/0 gateway=8.8.8.8 target-scope=11 check-gateway=ping distance=1 comment="Default via ISP1 (recursive)"
add dst-address=0.0.0.0/0 gateway=1.1.1.1 target-scope=11 check-gateway=ping distance=2 comment="Default via ISP2 (recursive)"
add dst-address=8.8.8.8/32 blackhole distance=20 comment="Keep ISP1 check host off ISP2"
add dst-address=1.1.1.1/32 blackhole distance=20 comment="Keep ISP2 check host off ISP1"
/ip firewall nat
add chain=srcnat out-interface=ether1 action=masquerade comment="NAT ISP1"
add chain=srcnat out-interface=ether2 action=masquerade comment="NAT ISP2"
/tool netwatch
add host=8.8.8.8 interval=5s timeout=1s comment="ISP1 health" down-script=":log warning \"ISP1 DOWN\"" up-script=":log info \"ISP1 UP\""
