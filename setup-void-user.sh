#!/bin/bash
set -euo pipefail

flatpak --user remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
flatpak --user install -y --or-update io.github.flattool.Warehouse com.github.tchx84.Flatseal com.brave.Browser com.github.PintaProject.Pinta
mkdir -p $HOME/.config/sway
cp /etc/sway/config $HOME/.config/sway/config
sed -i 's/^set \$menu wmenu-run/set $menu rofi -show combi/' $HOME/.config/sway/config

cat > $HOME/.bashrc << 'EOF'
# If not running interactively, don't do anything
[[ $- != *i* ]] && return

alias ls='ls --color=auto'
PS1='[\u@\h \W]\$ '
export PATH="$HOME/.local/bin:$HOME/.local/share/flatpak/exports/bin:/var/lib/flatpak/exports/bin:$PATH"
export XDG_CURRENT_DESKTOP=sway
export EDITOR=micro
export VISUAL=micro
export DOTNET_ROOT="$HOME/.dotnet"
export PATH="$DOTNET_ROOT:$DOTNET_ROOT/tools:$PATH"
EOF

cat > $HOME/.bash_profile << 'EOF'
[ -f $HOME/.bashrc ] && . $HOME/.bashrc
#For the M1 Core this is correct. May vary for other chips
#export WLR_DRM_DEVICES=/dev/dri/card0
if [ -z "$DISPLAY" ] && [ -z "$WAYLAND_DISPLAY" ] && [ "$(tty)" = "/dev/tty1" ]; then
	# PipeWire shares sway's D-Bus session and dies with it, so exiting and
	# relaunching sway never leaves a stale instance holding the audio devices.
	dbus-run-session sh -c 'pipewire & sway; kill $!'
fi
EOF

# PipeWire launches wireplumber (session manager) and pipewire-pulse (for
# PulseAudio apps such as Brave) as children, via these config links.
mkdir -p $HOME/.config/pipewire/pipewire.conf.d
ln -sf /usr/share/examples/wireplumber/10-wireplumber.conf $HOME/.config/pipewire/pipewire.conf.d/
ln -sf /usr/share/examples/pipewire/20-pipewire-pulse.conf $HOME/.config/pipewire/pipewire.conf.d/

# sway is started via dbus-run-session, so the session bus has no
# WAYLAND_DISPLAY/SWAYSOCK; push them so D-Bus-activated services can see them.
cat >> $HOME/.config/sway/config << 'EOF'

exec dbus-update-activation-environment WAYLAND_DISPLAY SWAYSOCK XDG_CURRENT_DESKTOP

# Notifications (config in ~/.config/mako/config)
exec mako

# Screenshot: select an area, annotate in satty, then save (Ctrl+S) or copy (Ctrl+C).
# Esc in slurp cancels cleanly instead of opening an empty satty window.
bindsym $mod+Shift+s exec g=$(slurp) && grim -g "$g" - | satty --filename - --output-filename ~/Pictures/Screenshots/%Y-%m-%d_%H-%M-%S.png --copy-command wl-copy --early-exit
EOF
mkdir -p $HOME/Pictures/Screenshots

# mako: every notification disappears after 1 second, whatever the app or
# urgency asks for -- no mouse trip to dismiss; anything important is in logs.
mkdir -p $HOME/.config/mako
cat > $HOME/.config/mako/config << 'EOF'
default-timeout=1000
ignore-timeout=1
EOF

# --- xdg-desktop-portal-void (installed by setup-void-root.sh) ---
# Write our config first; setup-user.sh keeps an existing config and only
# fills in what's missing (portals.conf routing), then runs a health check.
mkdir -p $HOME/.config/xdg-desktop-portal-void
cat > $HOME/.config/xdg-desktop-portal-void/config << 'EOF'
# xdg-desktop-portal-void
# Defaults are fine for [filechooser], [screenshot], [print] and [access];
# see /usr/share/xdg-desktop-portal-void/config.sample for every knob.

[openuri]
# Backup rules. For http/https, ~/.config/mimeapps.list points straight at
# Brave's own .desktop entry, so xdg-desktop-portal launches it directly and
# never reaches this backend. These cover apps that explicitly ask to be
# prompted, plus anything with no registered handler at all.
https = flatpak run com.brave.Browser %u
http  = flatpak run com.brave.Browser %u
inode/directory = foot -- yazi %u
default = flatpak run com.brave.Browser %u
EOF

cat > $HOME/.config/mimeapps.list << 'EOF'
[Default Applications]
x-scheme-handler/http=com.brave.Browser.desktop
x-scheme-handler/https=com.brave.Browser.desktop
application/pdf=com.brave.Browser.desktop
inode/directory=yazi.desktop
EOF

/usr/share/xdg-desktop-portal-void/setup-user.sh

# --- Code junk ---
# .NET isn't in the Void repos; install the current LTS SDK into ~/.dotnet.
# Re-running is safe: dotnet-install.sh skips a version that's already there.
DOTNET_TMP=$(mktemp -d)
xbps-fetch -o "$DOTNET_TMP/dotnet-install.sh" https://dot.net/v1/dotnet-install.sh
bash "$DOTNET_TMP/dotnet-install.sh" --channel LTS --install-dir "$HOME/.dotnet"
rm -rf "$DOTNET_TMP"

# Claude Code sandbox: build the image (rootless podman) and install the
# claude-sandbox launcher. Rebuilding picks up the latest Claude Code.
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
podman build -t claude-sandbox:latest "$SCRIPT_DIR/container"
mkdir -p $HOME/.local/bin
cp "$SCRIPT_DIR/container/claude-sandbox" $HOME/.local/bin/claude-sandbox
chmod +x $HOME/.local/bin/claude-sandbox

echo "For your own sanity you should reboot the machine at this point."
