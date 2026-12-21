#!/bin/bash
set -euo pipefail

xbps-fetch https://raw.githubusercontent.com/vociva/svc/refs/heads/main/install.sh -o install-svc.sh
chmod +x install-svc.sh
./install-svc.sh

# freerdp: use sdl3-freerdp3 (Wayland-native), not xfreerdp3 (X11 via Xwayland)
xbps-install -y curl elogind dbus socklog-void mesa-dri sway flatpak foot yazi rofi micro xdg-desktop-portal grim slurp desktop-file-utils cups freerdp pipewire wireplumber wiremix NetworkManager NetworkManager-openvpn

# yazi extras: previews (video, pdf, archives, json, images, svg), search/jump, icons, clipboard
xbps-install -y ffmpeg6 poppler 7zip jq ImageMagick resvg fd ripgrep fzf zoxide nerd-fonts-symbols-ttf wl-clipboard file

# graphics: vector (inkscape), photos (darktable), screenshot markup (satty)
xbps-install -y inkscape darktable satty

# --- Code junk ---
# Toolchains come from container/dev-packages.txt, the same list the
# claude-sandbox image installs, so host and container stay in step.
# .NET isn't packaged for Void, so setup-void-user.sh installs it per-user with
# Microsoft's dotnet-install.sh. podman is host-only (runs the sandbox).
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
xbps-install -y podman $(sed 's/#.*//' "$SCRIPT_DIR/container/dev-packages.txt")

# xdg-desktop-portal-void: Screenshot, FileChooser (yazi), AppChooser, Access, Print.
# Static musl binaries from the latest release; install.sh verifies SHA256SUMS.
# Pin a release with: bash install.sh --version vYYYY.MM.DD
PORTAL_TMP=$(mktemp -d)
xbps-fetch -o "$PORTAL_TMP/install.sh" \
  https://github.com/vociva/xdg-desktop-portal-void/releases/latest/download/install.sh
bash "$PORTAL_TMP/install.sh"
rm -rf "$PORTAL_TMP"

# pkg: xbps wrapper that snapshots critical packages (kernel, boot, mesa, ...)
# before a transaction changes them; `pkg rollback` restores one.
# Runs after all xbps installs so the first snapshot is the known-good base.
PKG_TMP=$(mktemp -d)
xbps-fetch -o "$PKG_TMP/install.sh" \
  https://github.com/vociva/pkg/releases/latest/download/install.sh
bash "$PKG_TMP/install.sh"
rm -rf "$PKG_TMP"
/usr/local/bin/pkg snapshot

svc a dbus
svc a elogind
svc a socklog-unix
svc a nanoklogd
svc a cupsd

echo "%wheel ALL=(ALL:ALL) ALL" | tee /etc/sudoers.d/10-wheel

useradd -m -s /bin/bash jbrimley
usermod -aG wheel,video,input,audio,network jbrimley
passwd jbrimley

# --- Networking: hand over from the installer's dhcpcd + wpa_supplicant ---
# Done last: the swap drops the connection the steps above download over.
# NetworkManager drives wpa_supplicant itself (over D-Bus), so the package
# stays but its service goes. The `network` group may manage connections
# without sudo (NetworkManager's polkit rule). Re-add Wi-Fi with nmtui after
# rebooting; VPNs (e.g. Proton WireGuard .conf) import with
#   nmcli connection import type wireguard file proton.conf
svc remove dhcpcd || true
svc remove wpa_supplicant || true
svc a NetworkManager
