# L2TP/IPsec remote access server (reference, RouterOS v7)
# Documentation values only. Replace placeholders on the router; never commit real secrets.
#
/ip pool
add name=L2TP-POOL ranges=10.50.50.10-10.50.50.100
/ppp profile
add name=L2TP-Profile local-address=10.50.50.1 remote-address=L2TP-POOL dns-server=192.168.10.1 use-encryption=required change-tcp-mss=yes only-one=yes
/interface l2tp-server server
set enabled=yes default-profile=L2TP-Profile authentication=mschap2 use-ipsec=required ipsec-secret="<IPSEC_PSK>"
/ppp secret
add name=vpnuser1 password="<STRONG_PASSWORD>" service=l2tp profile=L2TP-Profile
add name=vpnuser2 password="<STRONG_PASSWORD>" service=l2tp profile=L2TP-Profile
/ip firewall filter
add chain=input protocol=udp dst-port=500,4500 action=accept comment="L2TP/IPsec IKE" place-before=0
add chain=input protocol=ipsec-esp action=accept comment="L2TP/IPsec ESP" place-before=0
add chain=input protocol=udp dst-port=1701 ipsec-policy=in,ipsec action=accept comment="L2TP only inside IPsec" place-before=0
add chain=forward src-address=10.50.50.0/24 dst-address=192.168.10.0/24 action=accept comment="VPN users to LAN" place-before=0
/ip firewall nat
add chain=srcnat src-address=10.50.50.0/24 out-interface=ether1 action=masquerade comment="VPN users to internet"
