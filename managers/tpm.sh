#!/bin/bash
set -euo pipefail

TPM_BIN="$HOME/.tmux/plugins/tpm/bin"

is_available() {
  [ -x "$TPM_BIN/install_plugins" ]
}

do_export() {
  # tpm reads plugins from ~/.tmux.conf directly
  return 0
}

do_install() {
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
  install) do_install ;;
  export)  do_export ;;
  update)  do_update ;;
  status)  do_status ;;
  *) echo "Usage: $0 {install|export|update|status}" >&2; exit 1 ;;
esac
