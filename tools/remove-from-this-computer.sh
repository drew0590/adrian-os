#!/usr/bin/env bash
# Remove AdrianOS and go back to plain Xubuntu.   bash tools/remove-from-this-computer.sh
set -uo pipefail
[ "$(id -u)" -ne 0 ] || { echo "Run this as yourself, not with sudo."; exit 1; }
command -v adrianos-apply-look >/dev/null && adrianos-apply-look --undo
sudo apt-get remove -y adrianos adrianos-welcome adrianos-settings adrianos-themes adrianos-grub-theme adrianos-branding
read -rp "Also remove the AdrianOS repository and key? [y/N] " a
if [ "${a,,}" = y ]; then
  sudo apt-get remove -y adrianos-keyring
  sudo rm -f /etc/apt/sources.list.d/adrianos.sources /etc/apt/sources.list.d/adrianos-local.sources /usr/share/keyrings/adrianos-archive-keyring.gpg
  sudo rm -rf /opt/adrianos
fi
echo "AdrianOS removed. Restart to see the Xubuntu boot screen again."
