# AdrianOS

AdrianOS 1.0 is built on Xubuntu 26.04.1 LTS. Underneath it is still Ubuntu, so apps and Ubuntu updates keep working.

## Install on an Xubuntu 26.04 computer

```bash
curl -fsSL https://drew0590.github.io/adrian-os/adrianos-archive-keyring.gpg | sudo tee /usr/share/keyrings/adrianos-archive-keyring.gpg >/dev/null
curl -fsSL https://drew0590.github.io/adrian-os/adrianos.sources | sudo tee /etc/apt/sources.list.d/adrianos.sources >/dev/null
sudo apt update && sudo apt install adrianos
```

Updates then arrive with your normal system updates.

## What's in here

| Folder | What it is |
|---|---|
| `src/` | The package sources: one folder per package, with `DEBIAN/` holding the control file and install scripts |
| `assets/` | The original Adrian artwork: peach icons, wallpaper, login background, boot splash |
| `tools/` | The build and install scripts (below) |
| `keys/` | **The private signing key.** It exists only on the build computer and `.gitignore` keeps it off GitHub. Keep a backup somewhere safe. Anyone who has it can sign updates that computers will trust as AdrianOS |
| `out/debs/` | The built `.deb` packages |
| `out/repo/` | The signed apt repository, published on the `gh-pages` branch at https://drew0590.github.io/adrian-os |
| `out/iso/` | The bootable AdrianOS ISO (after `build-iso.sh`) |

## The packages

| Package | What it does |
|---|---|
| `adrianos-branding` | Boot splash, wallpaper and login backgrounds, peach icon, system name "AdrianOS 1.0 (built on Xubuntu 26.04.1 LTS)". The name lives in `/usr/lib/os-release`, which the package takes over with `dpkg-divert`, so Ubuntu updates no longer overwrite it |
| `adrianos-settings` | The "AdrianOS" desktop session, made the default at the login screen. New accounts start with the AdrianOS theme, icons, sounds, wallpaper and peach menu button (defaults in `/etc/xdg/xdg-adrianos`, with Xubuntu's defaults underneath). Also sets up the login screen |
| `adrianos-themes` | GTK and window theme "AdrianOS" (Greybird recolored pink), icon theme "AdrianOS" (elementary Xfce plus the peach), and the chime sound theme "adrianos" |
| `adrianos-grub-theme` | Navy and pink boot menu |
| `adrianos-welcome` | The *Welcome to AdrianOS* app (opens at first login), the *About AdrianOS* app, and the `adrianos-apply-look` command |
| `adrianos-keyring` | The public key apt uses to trust the AdrianOS repository |
| `adrianos` | Metapackage that installs all of the above on top of `xubuntu-desktop-minimal` |

## Everyday commands

```bash
bash tools/build-packages.sh           # rebuild every .deb into out/debs (no sudo)
bash tools/build-repo.sh               # rebuild the signed apt repository (no sudo)
bash tools/install-on-this-computer.sh # install AdrianOS here (asks for your password)
sudo bash tools/build-iso.sh           # build the bootable ISO (1-3 hours, about 30 GB of working space)
bash tools/publish-repo.sh             # publish out/repo to GitHub Pages
bash tools/remove-from-this-computer.sh
```

To release a new version, change `VERSION`, run `build-packages.sh` and `build-repo.sh`, then run `publish-repo.sh`. Computers using the repository get the update with their normal updates.

## Existing accounts

Packages never change an account's own settings. To give an existing account the AdrianOS look, open **Welcome to AdrianOS** from the menu and click *Give my account the AdrianOS look*, or run `adrianos-apply-look`. To go back, run `adrianos-apply-look --undo`.

## Not done yet

- **Live USB boot screen:** the USB stick's own startup screen still shows Xubuntu's boot splash. Installed systems show the AdrianOS splash.
- **Installer:** the installer's slideshow and wording still say Xubuntu. The ISO's volume label is also unchanged, so the boot loaders keep finding the disc.
