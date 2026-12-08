#!/usr/bin/env bash
# Build AdrianOS-<version>-amd64.iso from the official Xubuntu 26.04.1 ISO.
#
#   sudo bash tools/build-iso.sh [WORK_DIR]
#
# WORK_DIR needs about 30 GB free (default: /mnt/sd/adrianos-iso-work if the SD card is
# mounted, else ~/AdrianOS/iso-work). The finished ISO goes in ~/AdrianOS/out/iso/.
# Needs: xorriso, squashfs-tools, curl  (sudo apt install xorriso squashfs-tools curl)
# Expect 1-3 hours on a small laptop: squashing the system layers is the slow part.
#
# How it works: the Xubuntu ISO holds three stacked system layers
#   minimal  ->  minimal.standard  ->  minimal.standard.live
# For each layer we mount it (with the already-rebuilt layers under it), install the AdrianOS
# packages into an overlay, fold the changes back into that layer and squash it again.
# Then the boot menu is rebranded and the ISO is rewritten with xorriso, keeping Xubuntu's
# original (Secure Boot signed) boot loaders.
set -Eeuo pipefail

ISO_URL_DIR="https://cdimage.ubuntu.com/xubuntu/releases/26.04/release"
ISO_NAME="xubuntu-26.04.1-desktop-amd64.iso"
LAYERS=(minimal minimal.standard minimal.standard.live)

[ "$(id -u)" -eq 0 ] || { echo "Run with sudo:  sudo bash $0 [WORK_DIR]"; exit 1; }
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OWNER="${SUDO_USER:-root}"
VERSION="$(cat "$ROOT/VERSION")"
SHORTVER="${VERSION%.0}"
DEBS="$ROOT/out/debs"
OUTDIR="$ROOT/out/iso"
OUT_ISO="$OUTDIR/AdrianOS-$SHORTVER-amd64.iso"

if [ -n "${1:-}" ]; then WORK="$1"
elif mountpoint -q /mnt/sd; then WORK=/mnt/sd/adrianos-iso-work
else WORK="$ROOT/iso-work"; fi

say() { printf '\n\033[1;35m==> %s\033[0m\n' "$*"; }
die() { printf '\n\033[1;31m%s\033[0m\n' "$*"; exit 1; }

for t in xorriso mksquashfs unsquashfs curl python3; do
  command -v "$t" >/dev/null || die "Missing $t. Install with: sudo apt install xorriso squashfs-tools curl"
done
ls "$DEBS"/adrianos_*_all.deb >/dev/null 2>&1 || die "No packages yet. As yourself run: bash tools/build-packages.sh"

mkdir -p "$WORK" "$OUTDIR"
free_gb=$(( $(df --output=avail -k "$WORK" | tail -1) / 1024 / 1024 ))
[ "$free_gb" -ge 28 ] || die "Only ${free_gb} GB free in $WORK; about 30 GB is needed. Pass another folder: sudo bash $0 /path/with/space"

MNT="$WORK/mnt"
cleanup() {
  set +e
  for m in "$MNT/root/run" "$MNT/root/dev/pts" "$MNT/root/dev" "$MNT/root/proc" "$MNT/root/sys" "$MNT/root/tmp/adrianos" "$MNT/root"; do
    mountpoint -q "$m" && umount -l "$m"
  done
  for m in "$MNT"/layer-* "$MNT"/new-* "$MNT/iso"; do
    mountpoint -q "$m" && umount -l "$m"
  done
}
trap cleanup EXIT

# ------------------------------------------------------------------ 1. the Xubuntu ISO
say "Getting $ISO_NAME"
cd "$WORK"
curl -fsSL "$ISO_URL_DIR/SHA256SUMS" -o SHA256SUMS
want="$(awk -v f="*$ISO_NAME" '$2==f{print $1}' SHA256SUMS)"
[ -n "$want" ] || die "Couldn't find $ISO_NAME in SHA256SUMS"
if [ ! -f "$ISO_NAME" ] || [ "$(cat "$ISO_NAME.ok" 2>/dev/null)" != "$want" ]; then
  curl -fL -C - -o "$ISO_NAME" "$ISO_URL_DIR/$ISO_NAME" || true
  echo "Checking the download…"
  have="$(sha256sum "$ISO_NAME" | cut -d' ' -f1)"
  [ "$have" = "$want" ] || { rm -f "$ISO_NAME"; die "The download was damaged (checksum mismatch). Run again to retry."; }
  echo "$want" > "$ISO_NAME.ok"
fi

mkdir -p "$MNT/iso" "$MNT/root"
mount -o loop,ro "$ISO_NAME" "$MNT/iso"
for L in "${LAYERS[@]}"; do [ -f "$MNT/iso/casper/$L.squashfs" ] || die "This ISO's layout is different from what this script expects (no casper/$L.squashfs)."; done
COMP="$(unsquashfs -s "$MNT/iso/casper/minimal.squashfs" | awk '/^Compression/{print $2}')"
echo "Layers are compressed with: $COMP"

NEW="$WORK/new"; mkdir -p "$NEW"
rm -rf "$WORK/merge" "$WORK/upper" "$WORK/ovwork"

# ------------------------------------------------------------------ 2. rebuild each layer
prev_full=""
lower_new=""   # colon list of rebuilt layers below the current one, top first
for L in "${LAYERS[@]}"; do
  if [ -f "$NEW/$L.squashfs" ] && [ -f "$NEW/$L.done" ]; then
    say "Layer $L already rebuilt (delete $NEW/$L.done to redo it)"
  else
    say "Layer $L: installing AdrianOS"
    mkdir -p "$MNT/layer-$L" "$WORK/upper" "$WORK/ovwork"
    mount -o loop,ro "$MNT/iso/casper/$L.squashfs" "$MNT/layer-$L"
    lower="$MNT/layer-$L${lower_new:+:$lower_new}"
    mount -t overlay overlay -o "lowerdir=$lower,upperdir=$WORK/upper,workdir=$WORK/ovwork,redirect_dir=off,index=off,metacopy=off,xino=off" "$MNT/root"

    R="$MNT/root"
    mount --bind /dev "$R/dev"; mount --bind /dev/pts "$R/dev/pts"
    mount -t proc proc "$R/proc"; mount -t sysfs sysfs "$R/sys"
    mount -t tmpfs tmpfs "$R/run"
    mkdir -p "$R/run/systemd/resolve" "$R/tmp/adrianos"
    cp -L /etc/resolv.conf "$R/run/systemd/resolve/stub-resolv.conf"
    cp -L /etc/resolv.conf "$R/run/systemd/resolve/resolv.conf"
    mount --bind "$DEBS" "$R/tmp/adrianos"
    printf '#!/bin/sh\nexit 101\n' > "$R/usr/sbin/policy-rc.d"; chmod 755 "$R/usr/sbin/policy-rc.d"

    in_chroot() { chroot "$R" /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root LANG=C.UTF-8 \
      DEBIAN_FRONTEND=noninteractive ADRIANOS_NO_GRUB_UPDATE=1 "$@"; }
    pkgs="$(cd "$DEBS" && ls -1 *.deb | grep -v '^adrianos-grub-theme_' | sed 's|^|/tmp/adrianos/|' | tr '\n' ' ')"
    pkgs="$pkgs /tmp/adrianos/$(cd "$DEBS" && ls adrianos-grub-theme_*.deb)"
    if ! in_chroot apt-get install -y --no-install-recommends --no-download $pkgs; then
      echo "Some needed packages aren't in this layer; downloading them…"
      in_chroot apt-get update
      in_chroot apt-get install -y --no-install-recommends $pkgs
    fi
    in_chroot apt-get clean
    rm -f "$R/usr/sbin/policy-rc.d"

    # Package lists and sizes the installer reads
    in_chroot dpkg-query -W --showformat='${binary:Package}\t${Version}\n' | sort > "$NEW/$L.manifest.full"
    if [ -n "$prev_full" ]; then
      awk -F'\t' 'NR==FNR{seen[$1]=$2; next} !($1 in seen) || seen[$1]!=$2' "$prev_full" "$NEW/$L.manifest.full" > "$NEW/$L.manifest"
    else
      cp "$NEW/$L.manifest.full" "$NEW/$L.manifest"
    fi
    umount "$R/tmp/adrianos" "$R/run" "$R/sys" "$R/proc" "$R/dev/pts" "$R/dev"
    du -sx --block-size=1 "$R" 2>/dev/null | cut -f1 > "$NEW/$L.size"
    umount "$R"
    # Leftovers from the build that shouldn't ship (only ever created in this layer's changes)
    rm -rf "$WORK/upper/tmp/adrianos" "$WORK/upper/var/cache/apt/"*.bin
    find "$WORK/upper/var/lib/apt/lists" -maxdepth 1 -type f ! -name lock -delete 2>/dev/null || true

    say "Layer $L: folding the changes in and squashing (slow)"
    rm -rf "$WORK/merge"
    unsquashfs -q -f -d "$WORK/merge" "$MNT/iso/casper/$L.squashfs"
    python3 -I "$ROOT/tools/overlay-merge.py" "$WORK/upper" "$WORK/merge"
    rm -f "$NEW/$L.squashfs"
    mksquashfs "$WORK/merge" "$NEW/$L.squashfs" -comp "$COMP" -xattrs -noappend -mem 1G -quiet -progress
    rm -rf "$WORK/merge" "$WORK/upper" "$WORK/ovwork"
    umount "$MNT/layer-$L"
    touch "$NEW/$L.done"
  fi
  prev_full="$NEW/$L.manifest.full"
  mkdir -p "$MNT/new-$L"
  mountpoint -q "$MNT/new-$L" || mount -o loop,ro "$NEW/$L.squashfs" "$MNT/new-$L"
  lower_new="$MNT/new-$L${lower_new:+:$lower_new}"
done

# ------------------------------------------------------------------ 3. boot menu and disc info
say "Rebranding the boot menu"
B="$WORK/boot"; rm -rf "$B"; mkdir -p "$B/themes"
cp -r "$ROOT/build/pkg/adrianos-grub-theme/usr/share/grub/themes/adrianos" "$B/themes/adrianos"
theme_lines='if loadfont /boot/grub/themes/adrianos/dejavu_regular_16.pf2; then\
  loadfont /boot/grub/themes/adrianos/dejavu_regular_20.pf2\
  loadfont /boot/grub/themes/adrianos/dejavu_bold_20.pf2\
  insmod all_video\
  insmod gfxterm\
  insmod png\
  insmod gfxmenu\
  set gfxmode=auto\
  if terminal_output gfxterm; then set theme=/boot/grub/themes/adrianos/theme.txt; fi\
fi'
for f in grub.cfg loopback.cfg; do
  [ -f "$MNT/iso/boot/grub/$f" ] || continue
  sed -e '/^[[:space:]]*menuentry/ s/Xubuntu/AdrianOS/g' "$MNT/iso/boot/grub/$f" > "$B/$f"
  if [ "$f" = grub.cfg ]; then
    if grep -q '^loadfont unicode' "$B/$f"; then sed -i "/^loadfont unicode/a $theme_lines" "$B/$f"
    else sed -i "1i $theme_lines" "$B/$f"; fi
  fi
done
sed -i 's|Starting AdrianOS in %d seconds|Starting in %d seconds|' "$B/themes/adrianos/theme.txt"
printf 'AdrianOS %s (built on Xubuntu 26.04.1 LTS) - amd64 (%s)\n' "$SHORTVER" "$(date -u +%Y%m%d)" > "$B/info"

# ------------------------------------------------------------------ 4. checksums
say "Updating the disc checksums"
python3 -I - "$MNT/iso/md5sum.txt" "$B/md5sum.txt" "$NEW" "$B" "${LAYERS[@]}" <<'PY'
import hashlib, os, sys
src, dst, new, boot, *layers = sys.argv[1:]
repl = {}
for L in layers:
    for ext in (".squashfs", ".manifest", ".manifest.full", ".size"):
        p = os.path.join(new, L + ext)
        if os.path.exists(p):
            repl["./casper/" + L + ext] = p
for f in ("grub.cfg", "loopback.cfg"):
    if os.path.exists(os.path.join(boot, f)):
        repl["./boot/grub/" + f] = os.path.join(boot, f)
repl["./.disk/info"] = os.path.join(boot, "info")
for dp, _, fs in os.walk(os.path.join(boot, "themes")):
    for f in fs:
        p = os.path.join(dp, f)
        repl["./boot/grub/themes/" + os.path.relpath(p, os.path.join(boot, "themes"))] = p
def md5(p):
    h = hashlib.md5()
    with open(p, "rb") as fh:
        for b in iter(lambda: fh.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()
out, done = [], set()
for line in open(src):
    h, path = line.rstrip("\n").split(None, 1)
    path = path.strip()
    if path in repl:
        out.append("%s  %s" % (md5(repl[path]), path)); done.add(path)
    else:
        out.append(line.rstrip("\n"))
for path in sorted(set(repl) - done):
    out.append("%s  %s" % (md5(repl[path]), path))
open(dst, "w").write("\n".join(out) + "\n")
PY

# ------------------------------------------------------------------ 5. write the new ISO
say "Writing $OUT_ISO"
maps=()
for L in "${LAYERS[@]}"; do
  for ext in squashfs manifest manifest.full size; do
    [ -f "$NEW/$L.$ext" ] && maps+=(-map "$NEW/$L.$ext" "/casper/$L.$ext")
  done
done
for f in grub.cfg loopback.cfg; do [ -f "$B/$f" ] && maps+=(-map "$B/$f" "/boot/grub/$f"); done
maps+=(-map "$B/themes/adrianos" /boot/grub/themes/adrianos -map "$B/info" /.disk/info -map "$B/md5sum.txt" /md5sum.txt)

umount "$MNT"/new-* 2>/dev/null || true
umount "$MNT/iso"
rm -f "$OUT_ISO"
xorriso -indev "$WORK/$ISO_NAME" -outdev "$OUT_ISO" \
  -boot_image any replay \
  "${maps[@]}" \
  -end 2>&1 | grep -vE '^xorriso : UPDATE' || true
[ -s "$OUT_ISO" ] || die "xorriso didn't produce an ISO; see the messages above."
(cd "$OUTDIR" && sha256sum "$(basename "$OUT_ISO")" > "$(basename "$OUT_ISO").sha256")
chown -R "$OWNER": "$OUTDIR"

say "AdrianOS ISO ready"
ls -lh "$OUT_ISO"
echo "Checksum: $(cut -d' ' -f1 "$OUT_ISO.sha256")"
echo "The working files in $WORK can be deleted (keep $ISO_NAME there to skip the download next time)."
