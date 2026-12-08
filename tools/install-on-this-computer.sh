#!/usr/bin/env bash
# Install AdrianOS on this computer.
# Run as yourself, not with sudo:   bash tools/install-on-this-computer.sh [--local]
#
# Default: installs from the online repository, https://drew0590.github.io/adrian-os
# --local: installs from this folder's out/repo instead (no internet needed for AdrianOS parts)
#
# Also tidies up what the old adrian-theme install.sh changed, so the packages own everything.
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
URL="https://drew0590.github.io/adrian-os"
OLD_BACKUP="$HOME/.config/adrian-theme/backup"
say() { printf '\n\033[1;35m==> %s\033[0m\n' "$*"; }
LOCAL=0; [ "${1:-}" = --local ] && LOCAL=1

[ "$(id -u)" -ne 0 ] || { echo "Run this as yourself, not with sudo. It asks for your password."; exit 1; }
sudo -v

say "Undoing the old theme script's edits to system files"
for f in issue issue.net lsb-release; do
  if [ -f "$OLD_BACKUP/$f.saved" ] && grep -qs 'Adrian' "/etc/$f"; then
    sudo install -m 644 "$OLD_BACKUP/$f.saved" "/etc/$f"
    echo "    restored /etc/$f"
  fi
done
sudo rm -f /usr/share/lightdm/lightdm-gtk-greeter.conf.d/90-adrian.conf /etc/default/grub.d/99-adrian.cfg
# The old script left /etc/os-release as a plain file; adrianos-branding turns it back into the normal link.

say "Adding the AdrianOS repository"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
if [ $LOCAL = 1 ]; then
  REPO="$ROOT/out/repo"
  [ -f "$REPO/dists/resolute/InRelease" ] || { echo "No local repository. Run: bash tools/build-packages.sh && bash tools/build-repo.sh"; exit 1; }
  sudo install -d -m 755 /opt/adrianos
  sudo rm -rf /opt/adrianos/repo
  sudo cp -r "$REPO" /opt/adrianos/repo
  sudo chmod -R a+rX /opt/adrianos/repo
  cp "$REPO/adrianos-archive-keyring.gpg" "$TMP/key.gpg"
  sudo tee /etc/apt/sources.list.d/adrianos-local.sources >/dev/null <<'EOF'
# AdrianOS packages from a local copy (tools/install-on-this-computer.sh --local)
Types: deb
URIs: file:/opt/adrianos/repo
Suites: resolute
Components: main
Signed-By: /usr/share/keyrings/adrianos-archive-keyring.gpg
EOF
else
  curl -fsSL "$URL/adrianos-archive-keyring.gpg" -o "$TMP/key.gpg"
  sudo tee /etc/apt/sources.list.d/adrianos.sources >/dev/null <<EOF
# AdrianOS updates (from adrianos-keyring)
Types: deb
URIs: $URL
Suites: resolute
Components: main
Signed-By: /usr/share/keyrings/adrianos-archive-keyring.gpg
EOF
fi
sudo install -m 644 "$TMP/key.gpg" /usr/share/keyrings/adrianos-archive-keyring.gpg

say "Installing AdrianOS"
sudo apt-get update
sudo apt-get install -y -o Dpkg::Options::=--force-confnew adrianos

say "Done"
echo "Restart to see the boot screen and login screen."
echo "Your own account keeps its current look. To switch it over, open \"Welcome to AdrianOS\""
echo "from the menu and press \"Give my account the AdrianOS look\" (or run: adrianos-apply-look)."
