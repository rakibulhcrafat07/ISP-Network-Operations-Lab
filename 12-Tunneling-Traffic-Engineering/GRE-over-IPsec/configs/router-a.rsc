# GRE over IPsec - Router A (reference, RouterOS v7). Documentation values only.
# Replace <LONG_RANDOM_PSK> on the router; never commit the real secret.
#
/interface gre
add name=GRE-SecureB local-address=203.0.113.10 remote-address=198.51.100.20 ipsec-secret="<LONG_RANDOM_PSK>" allow-fast-path=no mtu=1400 keepalive=10s,10 comment="GRE over IPsec to Site B"
/ip address
add address=172.16.254.1/30 interface=GRE-SecureB comment="GRE over IPsec tunnel IP"
/routing ospf instance
add name=ospf-1 router-id=172.16.254.1
/routing ospf area
add name=backbone area-id=0.0.0.0 instance=ospf-1
/routing ospf interface-template
add area=backbone interfaces=GRE-SecureB type=ptp
add area=backbone networks=192.168.10.0/24 passive
/ip firewall filter
add chain=input protocol=udp dst-port=500,4500 src-address=198.51.100.20 action=accept comment="IKE from Site B" place-before=0
add chain=input protocol=ipsec-esp src-address=198.51.100.20 action=accept comment="ESP from Site B" place-before=0
add chain=input protocol=gre src-address=198.51.100.20 ipsec-policy=in,ipsec action=accept comment="GRE only if decrypted" place-before=0
add chain=input protocol=ospf in-interface=GRE-SecureB action=accept comment="OSPF over secure GRE" place-before=0
add chain=forward in-interface=GRE-SecureB action=accept comment="From Site B" place-before=0
add chain=forward out-interface=GRE-SecureB action=accept comment="To Site B" place-before=0
/ip firewall mangle
add chain=forward out-interface=GRE-SecureB protocol=tcp tcp-flags=syn action=change-mss new-mss=clamp-to-pmtu passthrough=yes comment="Clamp MSS into secure GRE"
add chain=forward in-interface=GRE-SecureB protocol=tcp tcp-flags=syn action=change-mss new-mss=clamp-to-pmtu passthrough=yes comment="Clamp MSS from secure GRE"
