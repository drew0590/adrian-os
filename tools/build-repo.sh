#!/usr/bin/env bash
# Build a signed apt repository from out/debs into out/repo. No sudo needed.
#   bash tools/build-repo.sh
# Copy out/repo anywhere apt can reach (a web host, GitHub Pages, a USB stick) and point
# /etc/apt/sources.list.d/adrianos.sources at it (see out/repo/adrianos.sources).
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export GNUPGHOME="$ROOT/keys/gnupg"
KEY_NAME="AdrianOS Archive Signing Key"
SUITE=resolute
REPO="$ROOT/out/repo"

rm -rf "$REPO"
install -d "$REPO/pool/main/a/adrianos" "$REPO/dists/$SUITE/main/binary-amd64" "$REPO/dists/$SUITE/main/binary-all"
cp "$ROOT"/out/debs/*.deb "$REPO/pool/main/a/adrianos/"

cd "$REPO"
for arch in amd64 all; do
  d="dists/$SUITE/main/binary-$arch"
  dpkg-scanpackages --multiversion pool /dev/null 2>/dev/null > "$d/Packages"
  gzip -9nk "$d/Packages"
  xz -9k "$d/Packages"
  printf 'Archive: %s\nComponent: main\nOrigin: AdrianOS\nLabel: AdrianOS\nArchitecture: %s\n' "$SUITE" "$arch" > "$d/Release"
done

cd "dists/$SUITE"
files="$(find main -type f | sort)"
{
  echo "Origin: AdrianOS"
  echo "Label: AdrianOS"
  echo "Suite: $SUITE"
  echo "Codename: $SUITE"
  echo "Version: $(cat "$ROOT/VERSION")"
  echo "Date: $(LC_ALL=C date -Ru)"
  echo "Architectures: amd64 all"
  echo "Components: main"
  echo "Description: AdrianOS packages (built on Xubuntu 26.04)"
  for sum in MD5Sum:md5sum SHA1:sha1sum SHA256:sha256sum SHA512:sha512sum; do
    echo "${sum%%:*}:"
    for f in $files; do printf ' %s %16d %s\n' "$("${sum##*:}" "$f" | cut -d' ' -f1)" "$(stat -c%s "$f")" "$f"; done
  done
} > Release
gpg --batch --yes --local-user "$KEY_NAME" --clearsign -o InRelease Release
gpg --batch --yes --local-user "$KEY_NAME" -abs -o Release.gpg Release

cd "$REPO"
gpg --export "$KEY_NAME" > adrianos-archive-keyring.gpg
cat > adrianos.sources <<SRC
# AdrianOS update source: goes in /etc/apt/sources.list.d/adrianos.sources
Types: deb
URIs: https://drew0590.github.io/adrian-os
Suites: $SUITE
Components: main
Signed-By: /usr/share/keyrings/adrianos-archive-keyring.gpg
SRC
echo "Repository ready: $REPO"
