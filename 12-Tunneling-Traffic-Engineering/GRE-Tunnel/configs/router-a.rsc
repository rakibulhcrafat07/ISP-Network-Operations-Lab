# GRE tunnel - Router A (reference, RouterOS v7). Documentation values only.
#
/interface gre
add name=GRE-to-SiteB local-address=203.0.113.10 remote-address=198.51.100.20 mtu=1476 keepalive=10s,10 comment="GRE to Site B"
/ip address
add address=172.16.255.1/30 interface=GRE-to-SiteB comment="GRE tunnel IP"
/ip route
add dst-address=192.168.20.0/24 gateway=172.16.255.2 comment="Site B LAN via GRE"
/ip firewall filter
add chain=input protocol=gre src-address=198.51.100.20 action=accept comment="GRE from Site B" place-before=0
add chain=forward in-interface=GRE-to-SiteB dst-address=192.168.10.0/24 action=accept comment="Site B to Site A LAN" place-before=0
add chain=forward out-interface=GRE-to-SiteB src-address=192.168.10.0/24 action=accept comment="Site A LAN to Site B" place-before=0
/ip firewall nat
add chain=srcnat out-interface=GRE-to-SiteB action=accept comment="No NAT into GRE" place-before=0
/ip firewall mangle
add chain=forward out-interface=GRE-to-SiteB protocol=tcp tcp-flags=syn action=change-mss new-mss=clamp-to-pmtu passthrough=yes comment="Clamp MSS into GRE"
add chain=forward in-interface=GRE-to-SiteB protocol=tcp tcp-flags=syn action=change-mss new-mss=clamp-to-pmtu passthrough=yes comment="Clamp MSS from GRE"
