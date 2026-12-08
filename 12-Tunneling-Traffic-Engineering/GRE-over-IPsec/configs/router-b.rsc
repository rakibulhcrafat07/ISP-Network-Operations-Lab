# GRE over IPsec - Router B (reference, RouterOS v7). Documentation values only.
# Replace <LONG_RANDOM_PSK> on the router; never commit the real secret.
#
/interface gre
add name=GRE-SecureA local-address=198.51.100.20 remote-address=203.0.113.10 ipsec-secret="<LONG_RANDOM_PSK>" allow-fast-path=no mtu=1400 keepalive=10s,10 comment="GRE over IPsec to Site A"
/ip address
add address=172.16.254.2/30 interface=GRE-SecureA comment="GRE over IPsec tunnel IP"
/routing ospf instance
add name=ospf-1 router-id=172.16.254.2
/routing ospf area
add name=backbone area-id=0.0.0.0 instance=ospf-1
/routing ospf interface-template
add area=backbone interfaces=GRE-SecureA type=ptp
add area=backbone networks=192.168.20.0/24 passive
/ip firewall filter
add chain=input protocol=udp dst-port=500,4500 src-address=203.0.113.10 action=accept comment="IKE from Site A" place-before=0
add chain=input protocol=ipsec-esp src-address=203.0.113.10 action=accept comment="ESP from Site A" place-before=0
add chain=input protocol=gre src-address=203.0.113.10 ipsec-policy=in,ipsec action=accept comment="GRE only if decrypted" place-before=0
add chain=input protocol=ospf in-interface=GRE-SecureA action=accept comment="OSPF over secure GRE" place-before=0
add chain=forward in-interface=GRE-SecureA action=accept comment="From Site A" place-before=0
add chain=forward out-interface=GRE-SecureA action=accept comment="To Site A" place-before=0
/ip firewall mangle
add chain=forward out-interface=GRE-SecureA protocol=tcp tcp-flags=syn action=change-mss new-mss=clamp-to-pmtu passthrough=yes comment="Clamp MSS into secure GRE"
add chain=forward in-interface=GRE-SecureA protocol=tcp tcp-flags=syn action=change-mss new-mss=clamp-to-pmtu passthrough=yes comment="Clamp MSS from secure GRE"
