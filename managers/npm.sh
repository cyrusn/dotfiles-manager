#!/bin/bash
set -euo pipefail

LIST_FILE="$APPS_DIR/npm.txt"

is_available() {
  command -v npm >/dev/null 2>&1
}

do_export() {
  is_available || return 0
  mkdir -p "$APPS_DIR"
  if command -v jq >/dev/null 2>&1; then
    npm ls -g -depth=1 --json 2>/dev/null | jq -r '.dependencies // {} | keys[]' > "$LIST_FILE"
  else
    npm ls -g --depth=0 --parseable 2>/dev/null | tail -n +2 | xargs -n1 basename > "$LIST_FILE"
  fi
}

do_install() {
  is_available || return 0
  [ -f "$LIST_FILE" ] || return 0
  while IFS= read -r pkg || [ -n "$pkg" ]; do
    [ -z "$pkg" ] && continue
    [ "$pkg" = "npm" ] && continue
    npm install -g "$pkg" || echo "Warning: failed to install npm package $pkg" >&2
  done < "$LIST_FILE"
}

do_update() {
  is_available || return 0
  npm install -g npm@latest --no-audit --no-fund || true
  npm update -g --no-audit --no-fund || true
  do_export
}

do_status() {
  if ! is_available; then
    echo "not installed"
    return 0
  fi
  local count=0
  [ -f "$LIST_FILE" ] && count="$(grep -c '[^[:space:]]' "$LIST_FILE" || true)"
  echo "ready (${count} packages)"
}

case "${1:-}" in
  install) do_install ;;
  export)  do_export ;;
  update)  do_update ;;
  status)  do_status ;;
  *) echo "Usage: $0 {install|export|update|status}" >&2; exit 1 ;;
esac
