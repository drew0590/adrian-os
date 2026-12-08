#!/usr/bin/env bash
# Build every AdrianOS .deb into out/debs/. Runs as a normal user; no sudo needed.
#   bash tools/build-packages.sh
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="$(cat "$ROOT/VERSION")"
SRC="$ROOT/src"
STAGE="$ROOT/build/stage"
PKG="$ROOT/build/pkg"
OUT="$ROOT/out/debs"
export GNUPGHOME="$ROOT/keys/gnupg"
KEY_NAME="AdrianOS Archive Signing Key"

say() { printf '\033[1;35m==> %s\033[0m\n' "$*"; }

# ------------------------------------------------------------ signing key (step 4 needs it; the keyring package ships it)
if [ ! -d "$GNUPGHOME" ] || ! gpg --list-secret-keys "$KEY_NAME" >/dev/null 2>&1; then
  say "Creating the AdrianOS signing key (once)"
  install -d -m 700 "$GNUPGHOME"
  gpg --batch --gen-key <<EOF
%no-protection
Key-Type: RSA
Key-Length: 4096
Key-Usage: sign
Name-Real: $KEY_NAME
Expire-Date: 5y
%commit
EOF
fi

# ------------------------------------------------------------ generated artwork
say "Generating artwork"
rm -rf "$STAGE"
python3 -I "$ROOT/tools/make-assets.py" "$STAGE"

# ------------------------------------------------------------ assemble package trees
rm -rf "$PKG"
mkdir -p "$PKG" "$OUT"
for d in "$SRC"/*/; do
  name="$(basename "$d")"
  cp -a "$d" "$PKG/$name"
  [ -d "$STAGE/$name" ] && cp -a "$STAGE/$name/." "$PKG/$name/"
done

# adrianos-branding: artwork, plymouth spinner parts, system name
B="$PKG/adrianos-branding"
install -d "$B/usr/share/backgrounds/adrian" "$B/usr/share/icons/hicolor/scalable/apps" "$B/usr/share/adrianos"
install -m 644 "$ROOT"/assets/backgrounds/*.png "$B/usr/share/backgrounds/adrian/"
for s in 16 22 24 32 48 64 128 256; do
  install -D -m 644 "$ROOT/assets/icons/adrian-peach-$s.png" "$B/usr/share/icons/hicolor/${s}x${s}/apps/adrian-peach.png"
done
install -m 644 "$ROOT/assets/icons/adrian-peach.svg" "$B/usr/share/icons/hicolor/scalable/apps/adrian-peach.svg"
SPIN=/usr/share/plymouth/themes/spinner
for f in "$SPIN"/*.png; do
  case "$(basename "$f")" in watermark.png|bgrt-fallback.png) continue ;; esac
  install -m 644 "$f" "$B/usr/share/plymouth/themes/adrian/"
done
install -m 644 "$ROOT/assets/plymouth/watermark.png" "$B/usr/share/plymouth/themes/adrian/watermark.png"
printf '%s\n' "$VERSION" > "$B/usr/share/adrianos/version"

UBU=/usr/lib/os-release.ubuntu; [ -f "$UBU" ] || UBU=/usr/lib/os-release
base_ver="$(. "$UBU"; v="${VERSION:-$VERSION_ID}"; printf "%s" "${v%% (*}")"
PRETTY="AdrianOS ${VERSION%.0} (built on Xubuntu $base_ver)"
install -d "$B/usr/lib"
{
  grep -vE '^(PRETTY_NAME|VARIANT|VARIANT_ID|LOGO)=' "$UBU"
  printf 'PRETTY_NAME="%s"\nVARIANT="AdrianOS"\nVARIANT_ID=adrianos\nLOGO=adrian-peach\n' "$PRETTY"
} | sed '1{/^PRETTY_NAME/!s/^/PRETTY_NAME="'"$PRETTY"'"\n/}' | awk '!seen[$0]++' > "$B/usr/lib/os-release"
sed -i "s|@PRETTY@|$PRETTY|" "$B/etc/issue.d/adrianos.issue"

# adrianos-keyring: the public half of the signing key
install -d "$PKG/adrianos-keyring/usr/share/keyrings"
gpg --export "$KEY_NAME" > "$PKG/adrianos-keyring/usr/share/keyrings/adrianos-archive-keyring.gpg"

# ------------------------------------------------------------ finish and build
for dir in "$PKG"/*/; do
  name="$(basename "$dir")"
  doc="$dir/usr/share/doc/$name"
  install -d "$doc"
  cat > "$doc/copyright" <<EOF
AdrianOS — $name $VERSION
Artwork and scripts: the AdrianOS project.
EOF
  [ "$name" = adrianos-themes ] && cat >> "$doc/copyright" <<'EOF'

The AdrianOS GTK and window theme is a recoloured copy of Greybird
(Shimmer Project), used under its licence: see copyright.greybird.
EOF
  [ "$name" = adrianos-branding ] && cat >> "$doc/copyright" <<'EOF'

The boot-splash spinner and password-box images come from Plymouth's
"spinner" theme (GPL-2+).
EOF

  sed -i "s/@VERSION@/$VERSION/g" "$dir/DEBIAN/control"
  find "$dir" -path "$dir/DEBIAN" -prune -o -type d -exec chmod 755 {} +
  find "$dir" -path "$dir/DEBIAN" -prune -o -type f -exec chmod 644 {} +
  [ -d "$dir/usr/bin" ] && chmod 755 "$dir"/usr/bin/*
  chmod 755 "$dir/DEBIAN"
  for s in preinst postinst prerm postrm; do [ -f "$dir/DEBIAN/$s" ] && chmod 755 "$dir/DEBIAN/$s"; done
  chmod 644 "$dir/DEBIAN/control"
  (cd "$dir" && find . -path ./DEBIAN -prune -o -type f -printf '%P\0' | sort -z | xargs -0 -r md5sum > DEBIAN/md5sums)
  [ -s "$dir/DEBIAN/md5sums" ] || rm -f "$dir/DEBIAN/md5sums"
  conf="$(cd "$dir" && find etc -type f 2>/dev/null | sed 's|^|/|' || true)"
  if [ -n "$conf" ]; then printf '%s\n' $conf > "$dir/DEBIAN/conffiles"; chmod 644 "$dir/DEBIAN/conffiles"; fi
  size="$(du -sk --exclude=DEBIAN "$dir" | cut -f1)"
  sed -i "/^Installed-Size:/d; /^Version:/a Installed-Size: $size" "$dir/DEBIAN/control"
  find "$dir" -name __pycache__ -prune -exec rm -rf {} +
  dpkg-deb --root-owner-group -Zxz --build "$dir" "$OUT/${name}_${VERSION}_all.deb" >/dev/null
  echo "    built ${name}_${VERSION}_all.deb"
done
say "Packages are in $OUT"
