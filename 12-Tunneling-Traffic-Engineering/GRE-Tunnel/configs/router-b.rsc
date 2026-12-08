# GRE tunnel - Router B (reference, RouterOS v7). Documentation values only.
#
/interface gre
add name=GRE-to-SiteA local-address=198.51.100.20 remote-address=203.0.113.10 mtu=1476 keepalive=10s,10 comment="GRE to Site A"
/ip address
add address=172.16.255.2/30 interface=GRE-to-SiteA comment="GRE tunnel IP"
/ip route
add dst-address=192.168.10.0/24 gateway=172.16.255.1 comment="Site A LAN via GRE"
/ip firewall filter
add chain=input protocol=gre src-address=203.0.113.10 action=accept comment="GRE from Site A" place-before=0
add chain=forward in-interface=GRE-to-SiteA dst-address=192.168.20.0/24 action=accept comment="Site A to Site B LAN" place-before=0
add chain=forward out-interface=GRE-to-SiteA src-address=192.168.20.0/24 action=accept comment="Site B LAN to Site A" place-before=0
/ip firewall nat
add chain=srcnat out-interface=GRE-to-SiteA action=accept comment="No NAT into GRE" place-before=0
/ip firewall mangle
add chain=forward out-interface=GRE-to-SiteA protocol=tcp tcp-flags=syn action=change-mss new-mss=clamp-to-pmtu passthrough=yes comment="Clamp MSS into GRE"
add chain=forward in-interface=GRE-to-SiteA protocol=tcp tcp-flags=syn action=change-mss new-mss=clamp-to-pmtu passthrough=yes comment="Clamp MSS from GRE"
