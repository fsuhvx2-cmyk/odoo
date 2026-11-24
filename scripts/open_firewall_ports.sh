#!/usr/bin/env bash
# Open Talaria ports on NixOS (needs sudo)
set -euo pipefail
CONF=/etc/nixos/configuration.nix
if ! grep -q '8443' "$CONF"; then
  sudo sed -i 's/networking.firewall.allowedTCPPorts = \[ 8000 8069 8888 \];/networking.firewall.allowedTCPPorts = [ 8000 8069 8443 8888 ];/' "$CONF"
fi
sudo nixos-rebuild switch
echo "OK: TCP 8069 + 8443 should be open"
echo "Phone: https://$(ip -4 route get 1.1.1.1 | awk '{for(i=1;i<=NF;i++) if(\$i==\"src\"){print \$(i+1);exit}}'):8443/app/"
