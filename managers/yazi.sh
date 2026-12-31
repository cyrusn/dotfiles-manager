#!/bin/bash
set -euo pipefail

is_available() {
  command -v ya >/dev/null 2>&1
}

has_ya_pkg() {
  ya pkg --help >/dev/null 2>&1
}

do_export() {
  # yazi reads packages from ~/.config/yazi/package.toml directly
  return 0
}

do_install() {
  is_available || return 0
  if has_ya_pkg; then
    ya pkg install </dev/null
  else
    ya pack -i </dev/null
  fi
}

do_update() {
  is_available || return 0
  if has_ya_pkg; then
    ya pkg upgrade </dev/null || true
  else
    ya pack -u </dev/null || true
  fi
}

do_status() {
  if ! is_available; then
    echo "not installed"
    return 0
  fi
  if has_ya_pkg; then
    echo "ready (ya pkg)"
  else
    echo "ready (ya pack)"
  fi
}

case "${1:-}" in
  install) do_install ;;
  export)  do_export ;;
  update)  do_update ;;
  status)  do_status ;;
  *) echo "Usage: $0 {install|export|update|status}" >&2; exit 1 ;;
esac
