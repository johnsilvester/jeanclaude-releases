#!/usr/bin/env bash
#
# jeanclaude installer — curl | bash one-liner.
#
#   curl -fsSL https://raw.githubusercontent.com/johnsilvester/jeanclaude-releases/main/install.sh | bash
#
# Downloads the latest signed + notarized .dmg from the PUBLIC
# johnsilvester/jeanclaude-releases repo (the app SOURCE stays private),
# installs jeanclaude.app, and symlinks the `jeanclaude` CLI launcher onto
# your PATH. Once installed, the app self-updates via electron-updater.
#
# This is the canonical source. release.sh copies it to the releases repo
# root, which is what the one-liner above actually fetches.
#
# macOS only. No sudo required (installs to ~/Applications if /Applications
# isn't writable). No GitHub token needed — the releases repo is public.

set -euo pipefail

REPO="johnsilvester/jeanclaude-releases"
APP_NAME="jeanclaude.app"

# --- output helpers ---------------------------------------------------------
if [ -t 1 ]; then B='\033[1m'; BLUE='\033[1;34m'; GRN='\033[1;32m'; RED='\033[1;31m'; DIM='\033[2m'; R='\033[0m'
else B=''; BLUE=''; GRN=''; RED=''; DIM=''; R=''; fi
info() { printf '%b▶%b %s\n' "$BLUE" "$R" "$*"; }
ok()   { printf '%b✓%b %s\n' "$GRN" "$R" "$*"; }
die()  { printf '%b✗%b %s\n' "$RED" "$R" "$*" >&2; exit 1; }

# --- platform + arch --------------------------------------------------------
[ "$(uname -s)" = "Darwin" ] || die "jeanclaude is macOS only (detected $(uname -s))."

# Apple Silicon only for now. `uname -m` reports x86_64 under Rosetta even on
# Apple Silicon, so consult the CPU feature flag before rejecting a Mac as Intel.
if [ "$(uname -m)" = "arm64" ] || [ "$(sysctl -in hw.optional.arm64 2>/dev/null)" = "1" ]; then
  ARCH="arm64"
else
  die "jeanclaude currently supports Apple Silicon (arm64) Macs only — Intel support is planned."
fi
info "macOS / ${ARCH}"

# --- resolve the latest release (anonymous; public repo) --------------------
info "Finding the latest release…"
API="https://api.github.com/repos/${REPO}/releases/latest"
JSON="$(curl -fsSL "$API")" || die "Couldn't reach the GitHub releases API for ${REPO}."

DMG_URL="$(printf '%s\n' "$JSON" \
  | grep -Eo '"browser_download_url"[[:space:]]*:[[:space:]]*"[^"]+"' \
  | sed -E 's/.*"(https?:[^"]+)".*/\1/' \
  | grep -E "[-]${ARCH}\.dmg$" \
  | head -n1)"
[ -n "$DMG_URL" ] || die "No ${ARCH} .dmg in the latest release of ${REPO}."

TAG="$(printf '%s\n' "$JSON" \
  | grep -Eo '"tag_name"[[:space:]]*:[[:space:]]*"[^"]+"' \
  | sed -E 's/.*:[[:space:]]*"([^"]+)".*/\1/' | head -n1)"
info "Latest: ${TAG:-?}  ($(basename "$DMG_URL"))"

# --- download (temp dir, auto-cleaned) --------------------------------------
TMP="$(mktemp -d)"; MNT=""
cleanup() {
  [ -n "$MNT" ] && hdiutil detach -quiet "$MNT" >/dev/null 2>&1 || true
  rm -rf "$TMP"
}
trap cleanup EXIT
DMG="$TMP/jeanclaude.dmg"
info "Downloading…"
curl -fL -# "$DMG_URL" -o "$DMG" || die "Download failed."

# --- mount + locate the app -------------------------------------------------
MNT="$TMP/mnt"; mkdir -p "$MNT"
hdiutil attach -nobrowse -quiet "$DMG" -mountpoint "$MNT" || die "Couldn't mount the DMG."
[ -d "$MNT/$APP_NAME" ] || die "$APP_NAME not found inside the DMG."

# --- pick a destination (no sudo) -------------------------------------------
if [ -w /Applications ]; then DEST="/Applications"; else DEST="$HOME/Applications"; mkdir -p "$DEST"; fi

# --- install (ditto preserves the signed bundle + xattrs) -------------------
info "Installing to ${DEST}…"
rm -rf "$DEST/$APP_NAME"
ditto "$MNT/$APP_NAME" "$DEST/$APP_NAME" || die "Copy into ${DEST} failed."

# Defensive: curl-downloaded files don't carry com.apple.quarantine and the
# app is notarized, so this is a no-op in the happy path — but strip it anyway
# so a quarantined transfer can't trip the first-launch dialog.
xattr -dr com.apple.quarantine "$DEST/$APP_NAME" >/dev/null 2>&1 || true

# --- CLI launcher on PATH ---------------------------------------------------
SHIM="$DEST/$APP_NAME/Contents/Resources/app/bin/jeanclaude"
LINKED=""
if [ -x "$SHIM" ]; then
  for D in /usr/local/bin "$HOME/.local/bin"; do
    if [ -d "$D" ] && [ -w "$D" ]; then
      if ln -sf "$SHIM" "$D/jeanclaude" 2>/dev/null; then LINKED="$D/jeanclaude"; break; fi
    fi
  done
  if [ -z "$LINKED" ]; then
    mkdir -p "$HOME/.local/bin"
    if ln -sf "$SHIM" "$HOME/.local/bin/jeanclaude" 2>/dev/null; then LINKED="$HOME/.local/bin/jeanclaude"; fi
  fi
fi

# --- done -------------------------------------------------------------------
echo
ok "Installed jeanclaude ${TAG:-} → ${DEST}/${APP_NAME}"
if [ -n "$LINKED" ]; then
  printf '  %bjeanclaude%b              open the app\n' "$B" "$R"
  printf '  %bjeanclaude /path/to/repo%b  open cwd'"'"'d to a folder\n' "$B" "$R"
  LINK_DIR="$(dirname "$LINKED")"
  case ":$PATH:" in
    *":$LINK_DIR:"*) : ;;
    *) printf '\n  %bNote:%b %s is not on your PATH. Add it:\n    echo '"'"'export PATH="%s:$PATH"'"'"' >> ~/.zshrc\n' "$B" "$R" "$LINK_DIR" "$LINK_DIR" ;;
  esac
else
  printf '  Launch from Spotlight or %s/%s\n' "$DEST" "$APP_NAME"
fi
echo
printf '%bUpdates install automatically.%b jeanclaude checks for new versions in the background.\n' "$DIM" "$R"
