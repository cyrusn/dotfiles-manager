#!/bin/bash
set -euo pipefail

LIST_FILE="$APPS_DIR/Brewfile"

is_available() {
  command -v brew >/dev/null 2>&1
}

do_dump() {
  is_available || return 0
  mkdir -p "$APPS_DIR"
  local tmp
  tmp="$(mktemp)"
  if brew bundle dump --force --file="$tmp"; then
    mv "$tmp" "$LIST_FILE"
  else
    rm -f "$tmp"
    return 1
  fi
}

do_restore() {
  is_available || return 0
  [ -f "$LIST_FILE" ] || return 0
  brew update
  brew bundle --no-upgrade --file="$LIST_FILE"
  brew cleanup
  if [ "$(uname -s)" = "Darwin" ] && command -v qlmanage >/dev/null 2>&1; then
    qlmanage -r >/dev/null 2>&1 || true
  fi
}

do_update() {
  is_available || return 0
  export NONINTERACTIVE=1
  brew update
  brew upgrade
  do_dump
  brew cleanup
}

do_status() {
  if ! is_available; then
    echo "not installed"
    return 0
  fi
  local count=0
  [ -f "$LIST_FILE" ] && count="$(grep -cE '^(brew|cask|tap|mas) ' "$LIST_FILE" || true)"
  echo "ready (${count} entries in Brewfile)"
}

case "${1:-}" in
  restore) do_restore ;;
  dump)    do_dump ;;
  update)  do_update ;;
  status)  do_status ;;
  *) echo "Usage: $0 {restore|dump|update|status}" >&2; exit 1 ;;
esac
