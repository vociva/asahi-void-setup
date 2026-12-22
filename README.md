# asahi-void-setup

Fast setup for Void Linux (glibc, aarch64) on Apple silicon via Asahi, with
Sway on top. Three stages, each run through the released `install.sh`, which
downloads the release tarball, checks it against `SHA256SUMS`, and runs that
stage's script from it.

```sh
xbps-fetch -o install.sh \
  https://github.com/vociva/asahi-void-setup/releases/latest/download/install.sh

bash install.sh disk     # Void live image, as root
bash install.sh system   # first boot of the new system, as root
bash install.sh user     # after rebooting, as your user
```

Each stage ends by printing the next command pinned to its release
(`--version vYYYY.MM.DD`), so all three run the same version. To read the
scripts before running anything: `bash install.sh fetch` unpacks the release
into the current directory. `-n` downloads and verifies but runs nothing.

## Stages

**disk** (`install-via-xbps.sh`). Run it after the Asahi installer has made
room. You partition the free space yourself with `cfdisk` (512M EFI System,
plus a Linux filesystem partition), and the script refuses anything with an
Apple partition type. It formats both partitions and installs `base-system`,
`asahi-base`, `asahi-audio` and GRUB. It then sets the hostname, timezone,
locale and root password, and copies the live image's Wi-Fi config across.

**system** (`setup-void-root.sh`). Syncs and updates everything, then installs:

- the desktop: Sway, foot, rofi, yazi (plus preview tools), mako, PipeWire and
  wiremix
- printing (CUPS) and remote desktop (FreeRDP's SDL client)
- graphics: Inkscape, darktable and satty
- the dev toolchains from `container/dev-packages.txt`, plus podman
- `svc`, `xdg-desktop-portal-void` and `pkg`, which takes its first snapshot

It enables services (dbus, elogind, logging, cupsd, chronyd, speakersafetyd)
and creates the user. Last of all it hands networking from
dhcpcd/wpa_supplicant to NetworkManager, so Wi-Fi is set up again with
`nmtui`.

It also installs the `net-coldplug` service (`sv/net-coldplug/run`), a
workaround for a boot race: if `wlan0` appears while udev is being handed from
runit's stage 1 to the supervised `udevd`, its event is lost and NetworkManager
never manages it. The service checks at each boot and replays the event if
needed. It logs to syslog as `net-coldplug`; if it can't fix the problem it
stays down, so `sv status net-coldplug` shows the failure.

**user** (`setup-void-user.sh`). Installs the Flatpaks (Brave, Pinta,
Flatseal, Warehouse) and writes the shell, Sway, PipeWire, mako and portal
config. It installs the .NET LTS SDK into `~/.dotnet`, then builds the
`claude-sandbox` podman image and installs its launcher.

The username is hard-coded (`jbrimley`) in the system stage.

## Releases

Every push to `main` cuts a release named after the date (`vYYYY.MM.DD`, then
`.2`, `.3` and so on for later releases the same day). Put
`[skip release]` in the commit subject to push without releasing. CI refuses
to release scripts that fail `bash -n` or have shellcheck errors.
