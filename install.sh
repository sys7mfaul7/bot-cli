#!/usr/bin/env bash
# install.sh - install / upgrade / check / uninstall bot-cli for the current user.
#   ./install.sh [--check] [--dry-run] [--upgrade] [--uninstall] [--prefix DIR]
# Installs into ~/.local/share/bot-cli (code) and links ~/.local/bin/bot. Never overwrites a file it
# did not install. Creates ~/.config/bots/host.toml only if missing. Idempotent: re-running is safe.
set -uo pipefail
SRC=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
PREFIX="$HOME/.local"; MODE=install; DRY=0
while [ $# -gt 0 ]; do case "$1" in
  --check) MODE=check;; --dry-run|-n) DRY=1;; --upgrade) MODE=upgrade;; --uninstall) MODE=uninstall;;
  --prefix) PREFIX=$2; shift;; -h|--help) sed -n 2,5p "$0"; exit 0;; *) echo "install.sh: unknown $1" >&2; exit 2;; esac; shift; done
DEST="$PREFIX/share/bot-cli"; BIN="$PREFIX/bin"; MAN="$DEST/manifest.txt"; CFG="$HOME/.config/bots"
TS=$(date -u +%Y%m%dT%H%M%SZ)
run() { if [ $DRY = 1 ]; then echo "  [dry-run] $*"; else "$@"; fi; }
say() { printf '%s\n' "$*"; }
host() { local h=""; [ -r /etc/hostname ] && h=$(tr -d ' \n\r' </etc/hostname); [ -n "$h" ] || h=$(uname -n); printf '%s' "${h%%.*}" | tr A-Z a-z; }

deps() {
  local miss=0 c
  say "host: $(host)   user: $(id -un)   prefix: $PREFIX"
  [ "${BASH_VERSINFO[0]}" -ge 4 ] && say "  ok    bash ${BASH_VERSION}" || { say "  FAIL  bash >= 4 needed"; miss=1; }
  for c in awk sed grep sort cut tr od sha256sum stat readlink mktemp find xargs base64; do
    command -v $c >/dev/null 2>&1 && say "  ok    $c" || { say "  FAIL  $c (required)"; miss=1; }; done
  local opt=("hermes:Hermes agent CLI (bot create/provision)" "bemenu:bot menu" "foot:terminal for bot menu actions"
             "bot-desktop:per-bot headless desktop helper" "bot-access:sandbox/full-access helper"
             "bot-sandbox-exec:sandbox command wrapper" "bot-matrix-login:Matrix login helper (optional)"
             "python3:needed by the sandbox/panel helpers and bot-matrix-avatar, not by bot itself"
             "curl:bot appearance (talks to the local image backend)" "waybar:status bar module")
  for c in "${opt[@]}"; do command -v "${c%%:*}" >/dev/null 2>&1 || [ -x "$BIN/${c%%:*}" ] && say "  ok    ${c%%:*}" || say "  warn  ${c%%:*} not found: ${c#*:}"; done
  [ -d /gnu/store ] && say "  note  Guix system: install missing packages yourself (bot-cli never runs guix or sudo)"
  return $miss
}
files() { (cd "$SRC" && find bin templates examples integrations library avatars -type f ! -name '*.orig' ! -name '*.pyc' 2>/dev/null; echo install.sh; echo README.md; echo DESIGN.md; echo LICENSE; echo VERSION) | sort -u; }

install_files() {
  say "installing into $DEST"
  run mkdir -p "$DEST" "$BIN"
  local f; for f in $(files); do [ -f "$SRC/$f" ] || continue
    [ "$SRC" = "$DEST" ] && continue
    run mkdir -p "$DEST/$(dirname "$f")"
    if [ $DRY = 1 ]; then echo "  [dry-run] copy $f"; else
      local tmp; tmp=$(mktemp "$DEST/$(dirname "$f")/.tmp.XXXXXX") && cp "$SRC/$f" "$tmp" && chmod "$(stat -c %a "$SRC/$f")" "$tmp" && mv -f "$tmp" "$DEST/$f"; fi
  done
  run chmod 755 "$DEST/bin/bot" "$DEST/bin/bot-matrix-avatar"
  local links=() n
  for n in bot bot-matrix-avatar; do
    local link="$BIN/$n" target="$DEST/bin/$n"
    if [ -L "$link" ] && [ "$(readlink -f "$link")" = "$(readlink -f "$target")" ]; then say "  ok    $link -> $target"; links+=("$link")
    elif [ -e "$link" ] || [ -L "$link" ]; then
      if grep -q 'bot-cli' "$link" 2>/dev/null; then run mv "$link" "$link.bak-botcli-$TS"; run ln -s "$target" "$link"; say "  relinked $link (old: $link.bak-botcli-$TS)"; links+=("$link")
      else say "  FAIL  $link exists and is not bot-cli; not touching it"; [ $n = bot ] && return 1; fi
    else run ln -s "$target" "$link"; say "  linked $link -> $target"; links+=("$link"); fi
  done
  [ $DRY = 1 ] || { files | sed "s|^|$DEST/|" >"$MAN"; printf '%s\n' "${links[@]}" >>"$MAN"; }
  if [ ! -f "$CFG/host.toml" ]; then
    say "  creating $CFG/host.toml (edit it for this host; it is never committed)"
    if [ $DRY = 0 ]; then mkdir -p "$CFG/bots.d"; chmod 700 "$CFG" "$CFG/bots.d"
      sed "s/^host = .*/host = \"$(host)\"/" "$SRC/examples/host.toml.example" >"$CFG/host.toml.tmp" && chmod 600 "$CFG/host.toml.tmp" && mv "$CFG/host.toml.tmp" "$CFG/host.toml"; fi
  else say "  ok    $CFG/host.toml kept"; fi
  say "done: $("$DEST/bin/bot" version 2>/dev/null || echo bot)   next: bot migrate --dry-run   (adopts existing Hermes profiles)"
}
case "$MODE" in
  check) deps;;
  install) deps || { say "missing required tools"; exit 1; }; install_files;;
  upgrade)
    if [ -d "$SRC/.git" ] && command -v git >/dev/null; then
      say "updating $SRC (fast-forward only)"
      [ -z "$(git -C "$SRC" status --porcelain)" ] || { say "local changes in $SRC; not pulling"; exit 1; }
      run git -C "$SRC" pull --ff-only || exit 1
    else say "no git checkout at $SRC: copy a newer release here, then re-run"; fi
    deps >/dev/null || { deps; exit 1; }; install_files;;
  uninstall)
    [ -f "$MAN" ] || { say "nothing installed ($MAN missing)"; exit 0; }
    while read -r f; do [ -e "$f" ] || [ -L "$f" ] || continue; run rm -f "$f"; done <"$MAN"
    run rm -f "$MAN"; say "removed bot-cli code; kept registry ($CFG), archives and state";;
esac
