#!/bin/bash
set -euo pipefail

LIST_FILE="$APPS_DIR/vscode.txt"

is_available() {
  command -v code >/dev/null 2>&1
}

do_export() {
  is_available || return 0
  mkdir -p "$APPS_DIR"
  code --list-extensions > "$LIST_FILE"
}

do_install() {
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
  do_export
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
  install) do_install ;;
  export)  do_export ;;
  update)  do_update ;;
  status)  do_status ;;
  *) echo "Usage: $0 {install|export|update|status}" >&2; exit 1 ;;
esac
