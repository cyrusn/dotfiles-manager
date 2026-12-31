#!/bin/bash
set -euo pipefail

LIST_FILE="$APPS_DIR/pip.txt"

is_available() {
  command -v pip3 >/dev/null 2>&1
}

is_externally_managed() {
  command -v python3 >/dev/null 2>&1 || return 1
  python3 -c '
import os, sys, sysconfig
in_venv = (sys.prefix != getattr(sys, "base_prefix", sys.prefix))
ext = os.path.exists(os.path.join(sysconfig.get_path("stdlib"), "EXTERNALLY-MANAGED"))
sys.exit(0 if (ext and not in_venv) else 1)
' 2>/dev/null
}

pip_install_flags() {
  if is_externally_managed; then
    echo "--break-system-packages"
    if [ "${EUID:-$(id -u)}" -ne 0 ]; then
      echo "--user"
    fi
  fi
}

list_user_packages() {
  pip3 list --not-required --format=freeze 2>/dev/null \
    | grep -vE '^(-e|pip==|setuptools==|wheel==)' || true
}

do_export() {
  is_available || return 0
  mkdir -p "$APPS_DIR"
  list_user_packages > "$LIST_FILE"
}

do_install() {
  is_available || return 0
  [ -f "$LIST_FILE" ] || return 0
  local flags=()
  while IFS= read -r f; do
    [ -n "$f" ] && flags+=("$f")
  done < <(pip_install_flags)

  while IFS= read -r pkg || [ -n "$pkg" ]; do
    [ -z "$pkg" ] && continue
    case "$pkg" in
      pip==*|setuptools==*|wheel==*) continue ;;
    esac
    pip3 install "${flags[@]}" "$pkg" || echo "Warning: failed to install pip3 package $pkg" >&2
  done < "$LIST_FILE"
}

do_update() {
  is_available || return 0
  local flags=()
  while IFS= read -r f; do
    [ -n "$f" ] && flags+=("$f")
  done < <(pip_install_flags)

  local pkgs
  pkgs="$(list_user_packages | cut -d '=' -f 1)"
  if [ -n "$pkgs" ]; then
    while IFS= read -r pkg; do
      [ -z "$pkg" ] && continue
      pip3 install -U "${flags[@]}" "$pkg" || echo "Warning: failed to update pip3 package $pkg" >&2
    done <<< "$pkgs"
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
  echo "ready (${count} packages)"
}

case "${1:-}" in
  install) do_install ;;
  export)  do_export ;;
  update)  do_update ;;
  status)  do_status ;;
  *) echo "Usage: $0 {install|export|update|status}" >&2; exit 1 ;;
esac
