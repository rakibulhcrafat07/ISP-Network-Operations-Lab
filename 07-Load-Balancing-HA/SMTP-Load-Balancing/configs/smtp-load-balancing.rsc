# SMTP inbound load balancing with one public IP (reference, RouterOS v7.4+)
# Documentation values only.
#
/ip firewall nat
add chain=dstnat dst-address=203.0.113.10 protocol=tcp dst-port=25 connection-state=new nth=2,1 action=dst-nat to-addresses=192.168.10.21 comment="SMTP-MX1-nth"
add chain=dstnat dst-address=203.0.113.10 protocol=tcp dst-port=25 action=dst-nat to-addresses=192.168.10.22 comment="SMTP-MX2"
add chain=dstnat dst-address=203.0.113.10 protocol=tcp dst-port=25 action=dst-nat to-addresses=192.168.10.21 comment="SMTP-MX1-fallback"
add chain=srcnat src-address=192.168.10.21 out-interface=ether1 action=src-nat to-addresses=203.0.113.10 comment="MX1 outbound" place-before=0
add chain=srcnat src-address=192.168.10.22 out-interface=ether1 action=src-nat to-addresses=203.0.113.10 comment="MX2 outbound" place-before=0
/ip firewall filter
add chain=forward connection-nat-state=dstnat protocol=tcp dst-port=25 action=accept comment="Allow port-forwarded SMTP" place-before=0
/tool netwatch
add host=192.168.10.21 type=tcp-conn port=25 interval=10s comment="MX1 health" down-script="/ip firewall nat disable [find comment~\"SMTP-MX1\"]; :log warning \"MX1 SMTP DOWN\"" up-script="/ip firewall nat enable [find comment~\"SMTP-MX1\"]; :log info \"MX1 SMTP UP\""
add host=192.168.10.22 type=tcp-conn port=25 interval=10s comment="MX2 health" down-script="/ip firewall nat disable [find comment=\"SMTP-MX2\"]; :log warning \"MX2 SMTP DOWN\"" up-script="/ip firewall nat enable [find comment=\"SMTP-MX2\"]; :log info \"MX2 SMTP UP\""
