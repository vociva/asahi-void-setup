#!/bin/bash
# Fetch a released asahi-void-setup and run one stage of it.
#
# Every stage downloads the release tarball, checks it against SHA256SUMS,
# unpacks it to a temporary directory and runs that stage's script from
# there. Run from inside an unpacked tarball, it uses the files next to it.
#
#   xbps-fetch -o install.sh \
#     https://github.com/vociva/asahi-void-setup/releases/latest/download/install.sh
#
#   bash install.sh disk     Void live image, as root: partition the free
#                            space, format, install the base system
#   bash install.sh system   installed system's first boot, as root
#   bash install.sh user     after rebooting, as your user (not root)
#   bash install.sh fetch    only download, verify and unpack into the
#                            current directory, to read before running
#
# Options:
#   --version TAG    use a specific release, e.g. v2026.12.21 (default: latest);
#                    each stage prints the next command pinned to its release
#   -n, --dry-run    download and verify, say what would run, change nothing
#   -h, --help       this text
set -euo pipefail

REPO="${SETUP_REPO:-vociva/asahi-void-setup}"
VERSION="latest"
DRY_RUN=0
STAGE=""
TARBALL="asahi-void-setup.tar.gz"

say() { printf '%s\n' "$*"; }
die() { printf 'install.sh: %s\n' "$*" >&2; exit 1; }

usage() {
	if [ -f "${BASH_SOURCE[0]:-}" ]; then
		sed -n '2,23p' "${BASH_SOURCE[0]}" | sed 's/^# \?//'
	else
		say "Fetch a released asahi-void-setup and run one stage of it."
		say "  bash install.sh disk|system|user|fetch [--version TAG] [-n]"
	fi
}

while [ $# -gt 0 ]; do
	case "$1" in
		disk|system|user|fetch)
			[ -z "$STAGE" ] || die "give one stage, not '$STAGE' and '$1'"
			STAGE="$1"; shift ;;
		--version) [ $# -ge 2 ] || die "--version needs a tag"; VERSION="$2"; shift 2 ;;
		--version=*) VERSION="${1#*=}"; shift ;;
		-n|--dry-run) DRY_RUN=1; shift ;;
		-h|--help) usage; exit 0 ;;
		*) die "unknown argument: $1 (try --help)" ;;
	esac
done
[ -n "$STAGE" ] || { usage; exit 2; }

case "$STAGE" in
	disk)   SCRIPT=install-via-xbps.sh ;;
	system) SCRIPT=setup-void-root.sh ;;
	user)   SCRIPT=setup-void-user.sh ;;
	fetch)  SCRIPT="" ;;
esac

# Check who we are before downloading anything.
if [ "$DRY_RUN" = 0 ]; then
	case "$STAGE" in
		disk|system) [ "$(id -u)" = 0 ] || die "the $STAGE stage needs root -- re-run with sudo (or as root)" ;;
		user) [ "$(id -u)" != 0 ] || die "run the user stage as your own user, not root" ;;
	esac
fi

# --- find the files ---------------------------------------------------------

SRC=""
if [ -f "${BASH_SOURCE[0]:-}" ]; then
	here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
	[ -f "$here/VERSION" ] && [ -f "$here/setup-void-root.sh" ] && SRC="$here"
fi

TMPDIR_OURS=""
cleanup() {
	if [ -n "$TMPDIR_OURS" ]; then rm -rf "$TMPDIR_OURS"; fi
}
trap cleanup EXIT

if [ -z "$SRC" ]; then
	# xbps-fetch first: it ships with xbps, so it is there even on the live image.
	if command -v xbps-fetch >/dev/null 2>&1; then
		fetch() { xbps-fetch -o "$2" "$1"; }
	elif command -v curl >/dev/null 2>&1; then
		fetch() { curl -fsSL -o "$2" -- "$1"; }
	elif command -v wget >/dev/null 2>&1; then
		fetch() { wget -qO "$2" -- "$1"; }
	else
		die "need xbps-fetch, curl or wget to download a release"
	fi

	if [ "$VERSION" = "latest" ]; then
		base="https://github.com/$REPO/releases/latest/download"
	else
		base="https://github.com/$REPO/releases/download/$VERSION"
	fi

	TMPDIR_OURS="$(mktemp -d)"
	say "Downloading $TARBALL ($VERSION)"
	fetch "$base/$TARBALL" "$TMPDIR_OURS/$TARBALL" || die "could not download $base/$TARBALL"

	# Verify before unpacking anything: the scripts run as root.
	fetch "$base/SHA256SUMS" "$TMPDIR_OURS/SHA256SUMS" \
		|| die "could not download SHA256SUMS for this release"
	want="$(awk -v f="$TARBALL" '$2 == f || $2 == "*"f {print $1}' "$TMPDIR_OURS/SHA256SUMS")"
	[ -n "$want" ] || die "SHA256SUMS has no entry for $TARBALL"
	got="$(sha256sum "$TMPDIR_OURS/$TARBALL" | cut -d' ' -f1)"
	[ "$want" = "$got" ] || die "checksum mismatch for $TARBALL
       expected $want
       got      $got"
	say "Checksum OK"

	mkdir -p "$TMPDIR_OURS/unpacked"
	tar -xzmf "$TMPDIR_OURS/$TARBALL" -C "$TMPDIR_OURS/unpacked"
	SRC="$(find "$TMPDIR_OURS/unpacked" -mindepth 1 -maxdepth 1 -type d | head -n1)"
	[ -f "$SRC/VERSION" ] || die "unexpected tarball layout: no VERSION"
else
	say "Using $SRC"
fi

FOUND_VERSION="$(cat "$SRC/VERSION")"
PIN="--version v$FOUND_VERSION"

if [ "$STAGE" = fetch ]; then
	dest="$PWD/$(basename "$SRC")"
	if [ "$DRY_RUN" = 1 ]; then
		say "  would: copy release $FOUND_VERSION to $dest"
		exit 0
	fi
	[ ! -e "$dest" ] || die "$dest already exists"
	cp -r "$SRC" "$dest"
	say "Unpacked release $FOUND_VERSION into $dest"
	say "Run a stage from there with: bash $dest/install.sh <disk|system|user>"
	exit 0
fi

[ -f "$SRC/$SCRIPT" ] || die "release $FOUND_VERSION has no $SCRIPT"

if [ "$DRY_RUN" = 1 ]; then
	say "  would: run $SCRIPT from release $FOUND_VERSION"
	exit 0
fi

say "Running the $STAGE stage ($SCRIPT) from release $FOUND_VERSION"
say ""
# Run from inside the release so relative paths (container/...) resolve.
(cd "$SRC" && bash "./$SCRIPT")

say ""
case "$STAGE" in
	disk)
		say "Next, after rebooting into the new system, as root:"
		say "  xbps-fetch -o install.sh https://github.com/$REPO/releases/download/v$FOUND_VERSION/install.sh"
		say "  bash install.sh system $PIN" ;;
	system)
		say "Next, after rebooting, log in as your user and run:"
		say "  xbps-fetch -o install.sh https://github.com/$REPO/releases/download/v$FOUND_VERSION/install.sh"
		say "  bash install.sh user $PIN"
		say "(NetworkManager now runs the network: if Wi-Fi is down, connect with nmtui first.)" ;;
	user)
		say "Setup complete. Reboot to start fresh." ;;
esac
