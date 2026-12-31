#!/bin/bash
set -euo pipefail

is_available() {
  command -v fish >/dev/null 2>&1 && fish -c "type -q fisher" 2>/dev/null
}

do_export() {
  # fisher reads/writes ~/.config/fish/fish_plugins directly
  return 0
}

do_install() {
  is_available || return 0
  fish -c "fisher update"
}

do_update() {
  is_available || return 0
  fish -c "fisher update" </dev/null || true
}

do_status() {
  if ! is_available; then
    echo "not installed"
    return 0
  fi
  local count=0
  local plugins_file="$HOME/.config/fish/fish_plugins"
  [ -f "$plugins_file" ] && count="$(grep -c '[^[:space:]]' "$plugins_file" || true)"
  echo "ready (${count} plugins in fish_plugins)"
}

case "${1:-}" in
  install) do_install ;;
  export)  do_export ;;
  update)  do_update ;;
  status)  do_status ;;
  *) echo "Usage: $0 {install|export|update|status}" >&2; exit 1 ;;
esac
