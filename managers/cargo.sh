#!/bin/bash
set -euo pipefail

LIST_FILE="$APPS_DIR/cargo.txt"

is_available() {
  command -v cargo >/dev/null 2>&1
}

do_export() {
  is_available || return 0
  mkdir -p "$APPS_DIR"
  cargo install --list 2>/dev/null | awk '/^[a-zA-Z0-9_-]+ v[0-9]/ {print $1}' > "$LIST_FILE" || true
}

do_install() {
  is_available || return 0
  [ -f "$LIST_FILE" ] || return 0
  while IFS= read -r pkg || [ -n "$pkg" ]; do
    [ -z "$pkg" ] && continue
    cargo install "$pkg" || echo "Warning: failed to install cargo crate $pkg" >&2
  done < "$LIST_FILE"
}

do_update() {
  is_available || return 0
  if [ -f "$LIST_FILE" ]; then
    while IFS= read -r pkg || [ -n "$pkg" ]; do
      [ -z "$pkg" ] && continue
      cargo install "$pkg" || true
    done < "$LIST_FILE"
  fi
  do_export
}

do_status() {
  if ! is_available; then
    echo "not installed"
    return 0
  fi
  local count=0
  [ -f "$LIST_FILE" ] && count="$(grep -c '[^[:space:]]' "$LIST_FILE" || true)"
  echo "ready (${count} crates)"
}

case "${1:-}" in
  install) do_install ;;
  export)  do_export ;;
  update)  do_update ;;
  status)  do_status ;;
  *) echo "Usage: $0 {install|export|update|status}" >&2; exit 1 ;;
esac
