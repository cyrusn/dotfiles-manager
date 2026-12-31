#!/bin/bash
set -euo pipefail

LIST_FILE="$APPS_DIR/vscode.txt"

is_available() {
  command -v code >/dev/null 2>&1
}

do_dump() {
  is_available || return 0
  mkdir -p "$APPS_DIR"
  code --list-extensions > "$LIST_FILE"
}

do_restore() {
  is_available || return 0
  [ -f "$LIST_FILE" ] || return 0
  while IFS= read -r ext || [ -n "$ext" ]; do
    [ -z "$ext" ] && continue
    code --install-extension "$ext" || echo "Warning: failed to install extension $ext" >&2
  done < "$LIST_FILE"
}

do_update() {
  is_available || return 0
  code --update-extensions || true
  do_dump
}

do_status() {
  if ! is_available; then
    echo "not installed"
    return 0
  fi
  local count=0
  [ -f "$LIST_FILE" ] && count="$(grep -c '[^[:space:]]' "$LIST_FILE" || true)"
  echo "ready (${count} extensions)"
}

case "${1:-}" in
  restore) do_restore ;;
  dump)    do_dump ;;
  update)  do_update ;;
  status)  do_status ;;
  *) echo "Usage: $0 {restore|dump|update|status}" >&2; exit 1 ;;
esac
