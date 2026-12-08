#!/usr/bin/env python3
"""Generate AdrianOS artwork that is derived from other files.

Writes into a staging tree (argument 1, normally build/stage):
  adrianos-themes/      GTK + xfwm4 theme "AdrianOS" (Greybird recoloured pink/peach),
                        icon theme "AdrianOS", sound theme "adrianos"
  adrianos-grub-theme/  GRUB boot-menu theme (background, fonts, theme.txt)

Only needs Python 3, Pillow and grub-mkfont, all present on Xubuntu.
"""
import colorsys
import math
import os
import re
import shutil
import struct
import subprocess
import sys
import wave

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "assets")
STAGE = os.path.abspath(sys.argv[1])

NAVY = (0x12, 0x17, 0x2E)
PINK = (0xF0, 0x6A, 0xA8)
PEACH = (0xFF, 0x7D, 0x4D)
TARGET_HUE = 332 / 360.0  # pink, a touch toward peach

FONT_DIR = "/usr/share/fonts/truetype/dejavu"


def font(size, bold=False):
    name = "DejaVuSans-Bold.ttf" if bold else "DejaVuSans.ttf"
    return ImageFont.truetype(os.path.join(FONT_DIR, name), size)


# --------------------------------------------------------------------- colour shifting
def shift_rgb(r, g, b):
    """Move Greybird's blue accents to AdrianOS pink; leave greys and other colours alone."""
    h, l, s = colorsys.rgb_to_hls(r / 255, g / 255, b / 255)
    if s < 0.25 or not (0.50 <= h <= 0.70):  # 180°..252°: the blues
        return r, g, b
    nr, ng, nb = colorsys.hls_to_rgb(TARGET_HUE, min(l * 0.97, 0.92), min(s * 1.0, 0.95))
    return round(nr * 255), round(ng * 255), round(nb * 255)


HEX = re.compile(r"#([0-9a-fA-F]{6}|[0-9a-fA-F]{3})\b")
RGB = re.compile(r"rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)")


def shift_text(text):
    def hex_sub(m):
        v = m.group(1)
        if len(v) == 3:
            v = "".join(c * 2 for c in v)
        r, g, b = (int(v[i:i + 2], 16) for i in (0, 2, 4))
        nr, ng, nb = shift_rgb(r, g, b)
        if (nr, ng, nb) == (r, g, b):
            return m.group(0)
        return "#%02x%02x%02x" % (nr, ng, nb)

    def rgb_sub(m):
        r, g, b = (int(m.group(i)) for i in (1, 2, 3))
        n = shift_rgb(r, g, b)
        if n == (r, g, b):
            return m.group(0)
        return "%s(%d, %d, %d" % ((m.group(0).split("(")[0],) + n)

    text = HEX.sub(hex_sub, text)
    text = RGB.sub(rgb_sub, text)
    return text


def shift_png(path):
    im = Image.open(path)
    mode = im.mode
    im = im.convert("RGBA")
    px = im.load()
    changed = False
    cache = {}
    for y in range(im.height):
        for x in range(im.width):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            key = (r, g, b)
            if key not in cache:
                cache[key] = shift_rgb(r, g, b)
            n = cache[key]
            if n != key:
                px[x, y] = n + (a,)
                changed = True
    if changed:
        if mode not in ("RGBA", "RGB"):
            im.save(path)
        else:
            im.convert(mode).save(path)


def recolour_tree(top):
    for dirpath, _, files in os.walk(top):
        for f in files:
            p = os.path.join(dirpath, f)
            if os.path.islink(p):
                continue
            ext = f.rsplit(".", 1)[-1].lower()
            if ext in ("css", "svg", "xpm", "rc", "themerc") or f in ("gtkrc", "themerc"):
                with open(p, encoding="utf-8", errors="surrogateescape") as fh:
                    t = fh.read()
                n = shift_text(t)
                if n != t:
                    with open(p, "w", encoding="utf-8", errors="surrogateescape") as fh:
                        fh.write(n)
            elif ext == "png":
                shift_png(p)


# --------------------------------------------------------------------- GTK + xfwm4 theme
def make_gtk_theme(out):
    src = "/usr/share/themes/Greybird"
    dst = os.path.join(out, "usr/share/themes/AdrianOS")
    if os.path.exists(dst):
        shutil.rmtree(dst)
    os.makedirs(dst)
    for part in ("gtk-2.0", "gtk-3.0", "gtk-4.0", "xfwm4", "xfce-notify-4.0"):
        if os.path.isdir(os.path.join(src, part)):
            shutil.copytree(os.path.join(src, part), os.path.join(dst, part), symlinks=True)
    recolour_tree(dst)

    # Navy title bars on the active window, so AdrianOS windows look like the boot screen.
    themerc = os.path.join(dst, "xfwm4", "themerc")
    with open(themerc) as fh:
        t = fh.read()
    t = re.sub(r"(?m)^active_text_color=.*$", "active_text_color=#3a1f33", t)
    with open(themerc, "w") as fh:
        fh.write("# AdrianOS window borders: Greybird by the Shimmer Project, recoloured for AdrianOS.\n" + t)

    with open(os.path.join(dst, "index.theme"), "w") as fh:
        fh.write("""[Desktop Entry]
Type=X-GNOME-Metatheme
Name=AdrianOS
Comment=AdrianOS theme (Greybird with AdrianOS pink and peach)
Encoding=UTF-8

[X-GNOME-Metatheme]
GtkTheme=AdrianOS
MetacityTheme=AdrianOS
IconTheme=AdrianOS
CursorTheme=DMZ-White
ButtonLayout=menu:minimize,maximize,close
""")
    doc = os.path.join(out, "usr/share/doc/adrianos-themes")
    os.makedirs(doc, exist_ok=True)
    shutil.copy("/usr/share/doc/greybird-gtk-theme/copyright", os.path.join(doc, "copyright.greybird"))


# --------------------------------------------------------------------- icon theme
def make_icon_theme(out):
    base = os.path.join(out, "usr/share/icons/AdrianOS")
    if os.path.exists(base):
        shutil.rmtree(base)
    sizes = [16, 22, 24, 32, 48, 64, 128, 256]
    dirs = []
    names_apps = ["adrian-peach", "distributor-logo", "xubuntu-logo-menu", "adrianos-welcome", "adrianos-about"]
    names_places = ["start-here", "distributor-logo", "xubuntu-logo"]
    for s in sizes:
        for ctx, names in (("apps", names_apps), ("places", names_places)):
            d = "%s/%d" % (ctx, s)
            dirs.append(d)
            os.makedirs(os.path.join(base, d), exist_ok=True)
            for n in names:
                shutil.copy(os.path.join(ASSETS, "icons", "adrian-peach-%d.png" % s), os.path.join(base, d, n + ".png"))
    for ctx, names in (("apps", names_apps), ("places", names_places)):
        d = "%s/scalable" % ctx
        dirs.append(d)
        os.makedirs(os.path.join(base, d), exist_ok=True)
        for n in names:
            shutil.copy(os.path.join(ASSETS, "icons", "adrian-peach.svg"), os.path.join(base, d, n + ".svg"))

    lines = ["[Icon Theme]", "Name=AdrianOS", "Comment=AdrianOS icons: elementary Xfce with the AdrianOS peach",
             "Inherits=elementary-xfce,gnome,hicolor", "Example=start-here", "Directories=" + ",".join(dirs), ""]
    for d in dirs:
        ctx, s = d.split("/")
        lines += ["[%s]" % d, "Context=%s" % ("Applications" if ctx == "apps" else "Places")]
        if s == "scalable":
            lines += ["Size=64", "MinSize=8", "MaxSize=512", "Type=Scalable", ""]
        else:
            lines += ["Size=%s" % s, "Type=Fixed", ""]
    with open(os.path.join(base, "index.theme"), "w") as fh:
        fh.write("\n".join(lines))


# --------------------------------------------------------------------- sound theme
RATE = 44100


def tone(freqs, dur, vol=0.35, attack=0.01, decay=None, start=0.0):
    """List of samples for notes (Hz) played together, soft bell-like envelope."""
    n = int(RATE * dur)
    decay = decay or dur
    out = []
    for i in range(n):
        t = i / RATE
        env = min(1.0, t / attack) * math.exp(-3.2 * t / decay)
        v = 0.0
        for f in freqs:
            v += math.sin(2 * math.pi * f * t) + 0.25 * math.sin(2 * math.pi * 2 * f * t) * math.exp(-6 * t)
        out.append(vol * env * v / max(1, len(freqs)))
    return out


def sequence(notes, gap, tail):
    """notes: list of (freq or [freqs]); each starts `gap` s after the previous and rings for `tail` s."""
    total = int(RATE * (gap * (len(notes) - 1) + tail)) + 1
    buf = [0.0] * total
    for k, f in enumerate(notes):
        fs = f if isinstance(f, (list, tuple)) else [f]
        s = tone(fs, tail)
        o = int(RATE * gap * k)
        for i, v in enumerate(s):
            buf[o + i] += v
    return buf


def write_wav(path, samples):
    peak = max(1e-9, max(abs(s) for s in samples))
    scale = min(1.0, 0.9 / peak)
    with wave.open(path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(RATE)
        frames = bytearray()
        for s in samples:
            v = int(max(-1, min(1, s * scale)) * 32000)
            frames += struct.pack("<hh", v, v)
        w.writeframes(bytes(frames))


def make_sound_theme(out):
    base = os.path.join(out, "usr/share/sounds/adrianos")
    d = os.path.join(base, "stereo")
    os.makedirs(d, exist_ok=True)
    C5, D5, E5, G5, A5, C6, E6, G4, E4 = 523.25, 587.33, 659.25, 783.99, 880.0, 1046.5, 1318.5, 392.0, 329.63
    sounds = {
        "desktop-login": sequence([C5, E5, G5, [C6, E6]], 0.12, 1.1),
        "service-login": sequence([C5, E5, G5, [C6, E6]], 0.12, 1.1),
        "desktop-logout": sequence([C6, G5, E5, C5], 0.12, 0.9),
        "service-logout": sequence([C6, G5, E5, C5], 0.12, 0.9),
        "bell": sequence([[A5, E6]], 0.1, 0.45),
        "message-new-instant": sequence([E5, A5], 0.09, 0.5),
        "message": sequence([E5, A5], 0.09, 0.5),
        "dialog-information": sequence([G5], 0.1, 0.5),
        "dialog-warning": sequence([E5, E5], 0.16, 0.35),
        "dialog-error": sequence([E4, G4], 0.14, 0.5),
        "complete": sequence([G5, C6], 0.1, 0.6),
        "device-added": sequence([C5, G5], 0.08, 0.4),
        "device-removed": sequence([G5, C5], 0.08, 0.4),
        "power-plug": sequence([E5, G5], 0.08, 0.35),
        "power-unplug": sequence([G5, E5], 0.08, 0.35),
        "trash-empty": sequence([D5, G4], 0.07, 0.35),
        "window-attention": sequence([A5, A5], 0.15, 0.3),
        "audio-volume-change": sequence([C6], 0.05, 0.12),
    }
    for name, s in sounds.items():
        write_wav(os.path.join(d, name + ".wav"), s)
    with open(os.path.join(base, "index.theme"), "w") as fh:
        fh.write("[Sound Theme]\nName=AdrianOS\nComment=Soft chimes for AdrianOS\nInherits=freedesktop\nDirectories=stereo\n\n[stereo]\nOutputProfile=stereo\n")


# --------------------------------------------------------------------- GRUB theme
def gradient_bg(w, h):
    im = Image.new("RGB", (w, h), NAVY)
    glow = Image.new("L", (w, h), 0)
    gd = ImageDraw.Draw(glow)
    gd.ellipse((w * 0.25, -h * 0.35, w * 0.75, h * 0.55), fill=70)
    glow = glow.filter(ImageFilter.GaussianBlur(w // 12))
    im.paste(Image.new("RGB", (w, h), (0x3A, 0x1F, 0x4A)), (0, 0), glow)
    return im


def make_grub_theme(out, dest="usr/share/grub/themes/adrianos"):
    base = os.path.join(out, dest)
    os.makedirs(base, exist_ok=True)
    W, H = 1920, 1080
    bg = gradient_bg(W, H)
    peach = Image.open(os.path.join(ASSETS, "icons", "adrian-peach-256.png")).convert("RGBA").resize((200, 200), Image.LANCZOS)
    bg.paste(peach, (W // 2 - 100, 110), peach)
    d = ImageDraw.Draw(bg)
    title = "AdrianOS"
    f = font(84, bold=True)
    tw = d.textlength(title, font=f)
    d.text(((W - tw) / 2, 325), title, font=f, fill=PINK)
    sub = "built on Xubuntu"
    fs = font(28)
    sw = d.textlength(sub, font=fs)
    d.text(((W - sw) / 2, 428), sub, font=fs, fill=(0xB8, 0xBD, 0xD9))
    bg.save(os.path.join(base, "background.png"), optimize=True)

    # Selection highlight, drawn as a 9-slice box: select_c.png is the centre, the rest are 1px edges.
    sel = PINK + (90,)
    for part, size in (("c", (8, 8)), ("n", (8, 2)), ("s", (8, 2)), ("e", (2, 8)), ("w", (2, 8)),
                       ("ne", (2, 2)), ("nw", (2, 2)), ("se", (2, 2)), ("sw", (2, 2))):
        col = sel if part == "c" else PINK + (220,)
        Image.new("RGBA", size, col).save(os.path.join(base, "select_%s.png" % part))
    # Menu panel behind the list
    for part, size in (("c", (8, 8)), ("n", (8, 2)), ("s", (8, 2)), ("e", (2, 8)), ("w", (2, 8)),
                       ("ne", (2, 2)), ("nw", (2, 2)), ("se", (2, 2)), ("sw", (2, 2))):
        col = (0x1B, 0x22, 0x40, 200) if part == "c" else (0x3A, 0x42, 0x66, 230)
        Image.new("RGBA", size, col).save(os.path.join(base, "menu_%s.png" % part))

    for size in (16, 20, 24, 32):
        for style, ttf in (("Regular", "DejaVuSans.ttf"), ("Bold", "DejaVuSans-Bold.ttf")):
            subprocess.run(["grub-mkfont", "-s", str(size), "-o",
                            os.path.join(base, "dejavu_%s_%d.pf2" % (style.lower(), size)),
                            os.path.join(FONT_DIR, ttf)], check=True)

    with open(os.path.join(base, "theme.txt"), "w") as fh:
        fh.write("""# AdrianOS boot menu
title-text: ""
desktop-image: "background.png"
desktop-image-scale-method: "crop"
desktop-color: "#12172e"
terminal-font: "DejaVu Sans Regular 16"
terminal-box: "menu_*.png"

+ boot_menu {
  left = 30%
  top = 50%
  width = 40%
  height = 34%
  menu_pixmap_style = "menu_*.png"
  item_font = "DejaVu Sans Regular 20"
  item_color = "#cfd3ea"
  selected_item_font = "DejaVu Sans Bold 20"
  selected_item_color = "#ffffff"
  selected_item_pixmap_style = "select_*.png"
  item_height = 40
  item_padding = 12
  item_spacing = 6
  icon_width = 0
  icon_height = 0
  item_icon_space = 0
  scrollbar = false
}

+ label {
  left = 0
  top = 90%
  width = 100%
  align = "center"
  id = "__timeout__"
  text = "Starting AdrianOS in %d seconds"
  color = "#b8bdd9"
  font = "DejaVu Sans Regular 16"
}

+ label {
  left = 0
  top = 94%
  width = 100%
  align = "center"
  text = "Arrow keys to choose  ·  Enter to start  ·  E to edit"
  color = "#6f7699"
  font = "DejaVu Sans Regular 16"
}
""")


def main():
    themes = os.path.join(STAGE, "adrianos-themes")
    grub = os.path.join(STAGE, "adrianos-grub-theme")
    make_gtk_theme(themes)
    make_icon_theme(themes)
    make_sound_theme(themes)
    make_grub_theme(grub)
    print("assets written to", STAGE)


if __name__ == "__main__":
    main()
