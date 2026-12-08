# IPsec Site-to-Site - Site B (reference, RouterOS v7)
# Documentation values only. Replace <LONG_RANDOM_PSK> with a real secret on the router; never commit it.
#
/ip ipsec profile
add name=S2S-P1 hash-algorithm=sha256 enc-algorithm=aes-256 dh-group=modp2048 lifetime=1d nat-traversal=yes
/ip ipsec peer
add name=Peer-SiteA address=203.0.113.10/32 local-address=198.51.100.20 profile=S2S-P1 exchange-mode=ike2
/ip ipsec identity
add peer=Peer-SiteA auth-method=pre-shared-key secret="<LONG_RANDOM_PSK>"
/ip ipsec proposal
add name=S2S-P2 auth-algorithms=sha256 enc-algorithms=aes-256-cbc pfs-group=modp2048 lifetime=1h
/ip ipsec policy
add peer=Peer-SiteA src-address=192.168.20.0/24 dst-address=192.168.10.0/24 tunnel=yes action=encrypt level=require proposal=S2S-P2
/ip firewall nat
add chain=srcnat src-address=192.168.20.0/24 dst-address=192.168.10.0/24 action=accept comment="IPsec NAT bypass" place-before=0
/ip firewall filter
add chain=input protocol=udp dst-port=500,4500 src-address=203.0.113.10 action=accept comment="IPsec IKE from Site A" place-before=0
add chain=input protocol=ipsec-esp src-address=203.0.113.10 action=accept comment="IPsec ESP from Site A" place-before=0
add chain=forward ipsec-policy=in,ipsec action=accept comment="Allow decrypted IPsec traffic" place-before=0
add chain=forward ipsec-policy=out,ipsec action=accept comment="Allow traffic going into IPsec" place-before=0
