#!/bin/bash
set -euo pipefail

TPM_BIN="$HOME/.tmux/plugins/tpm/bin"

is_available() {
  [ -x "$TPM_BIN/install_plugins" ]
}

do_dump() {
  # tpm reads plugins from ~/.tmux.conf directly
  return 0
}

do_restore() {
  is_available || return 0
  "$TPM_BIN/install_plugins"
}

do_update() {
  is_available || return 0
  "$TPM_BIN/update_plugins" all || true
}

do_status() {
  if ! is_available; then
    echo "not installed"
    return 0
  fi
  echo "ready (tpm)"
}

case "${1:-}" in
  restore) do_restore ;;
  dump)    do_dump ;;
  update)  do_update ;;
  status)  do_status ;;
  *) echo "Usage: $0 {restore|dump|update|status}" >&2; exit 1 ;;
esac
