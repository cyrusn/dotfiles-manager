#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/common.sh"
load_dfm_settings "$SCRIPT_DIR"

export DOTFILES_DIR="$BACKUP_DIR"
export GITHUB_MANIFEST
TREE_PY="$SCRIPT_DIR/core/tree.py"
STATE_DIR=""
trap 'rm -rf "${STATE_DIR:-}"' EXIT

require_cmd() {
  require_cmd_hint "$1" || exit 1
}

enable_backup() {
  local rel="${1%/}"
  local src="$HOME/$rel"
  local dst="$DOTFILES_DIR/$rel"

  if [ ! -e "$src" ] || [ -L "$src" ]; then
    echo "Skipping ~/$rel (missing or already a symlink)."
    return 1
  fi
  if [ -e "$dst" ]; then
    echo "Skipping ~/$rel ($dst already exists)."
    return 1
  fi

  mkdir -p "$(dirname "$dst")"
  mv "$src" "$dst"
  echo "[ON]  ~/$rel -> moved to backup"
  return 0
}

disable_backup() {
  local rel="${1%/}"
  local src="$DOTFILES_DIR/$rel"
  local dst="$HOME/$rel"

  if [ ! -e "$src" ]; then
    echo "Skipping ~/$rel (not found in $DOTFILES_DIR)."
    return 1
  fi

  if [ -L "$dst" ]; then
    rm "$dst"
  elif [ -e "$dst" ]; then
    echo "Error: $dst exists and is not a symlink; skipping ~/$rel." >&2
    return 1
  fi

  mkdir -p "$(dirname "$dst")"
  mv "$src" "$dst"
  echo "[Off] ~/$rel -> restored to local"
  return 0
}

delete_item() {
  local rel="${1%/}"
  [ "$rel" = ".config" ] && return 1
  [ -z "$rel" ] && return 1

  local hm_target="$HOME/$rel"
  local df_target="$DOTFILES_DIR/$rel"

  [ -L "$hm_target" ] || [ -e "$hm_target" ] && rm -rf "$hm_target"
  [ -L "$df_target" ] || [ -e "$df_target" ] && rm -rf "$df_target"
  echo "[Del] ~/$rel -> deleted"
  return 0
}

apply_pending() {
  local pending_file="$1"
  [ -s "$pending_file" ] || { echo "No pending changes to save."; return 0; }

  local del_list="" allow_del=1
  del_list="$(grep -E '^DEL\|' "$pending_file" | cut -d'|' -f2- || true)"
  if [ -n "$del_list" ]; then
    echo "The following items will be PERMANENTLY DELETED from ~/ and backup:"
    printf '%s\n' "$del_list" | sed 's/^/  - ~\//'
    printf "Confirm delete? [y/N] "
    read -r confirm_del
    [[ "$confirm_del" =~ ^[Yy]$ ]] || allow_del=0
  fi

  local need_stow=0
  while IFS='|' read -r target_state target_rel; do
    [ -z "$target_rel" ] && continue
    if [ "$target_state" = "ON" ]; then
      if enable_backup "$target_rel"; then
        need_stow=1
      fi
    elif [ "$target_state" = "OFF" ]; then
      disable_backup "$target_rel" || true
    elif [ "$target_state" = "DEL" ]; then
      if [ "$allow_del" -eq 1 ]; then
        delete_item "$target_rel" || true
      else
        echo "Skipped delete: ~/$target_rel"
      fi
    fi
  done < "$pending_file"

  if [ "$need_stow" -eq 1 ]; then
    if command -v python3 >/dev/null 2>&1 && [ -f "$SCRIPT_DIR/core/symlinks.py" ]; then
      python3 "$SCRIPT_DIR/core/symlinks.py" restore --quiet-ok
    else
      pushd "$DOTFILES_DIR" >/dev/null
      stow --ignore='\.DS_Store' -v -t ~ .
      popd >/dev/null
    fi
  fi
}

toggle_ui() {
  require_cmd stow
  require_cmd python3

  STATE_DIR="$(mktemp -d)"
  : > "$STATE_DIR/pending"

  local rc=0
  python3 "$TREE_PY" tui "$STATE_DIR/pending" || rc=$?
  if [ "$rc" -eq 0 ]; then
    apply_pending "$STATE_DIR/pending"
  fi
}

main() {
  local action="${1:-toggle}"
  case "$action" in
    toggle)   toggle_ui ;;
    status)   python3 "$TREE_PY" status ;;
    _preview) python3 "$TREE_PY" preview "${2:-}" ;;
    *)
      echo "Usage: $(basename "$0") [toggle|status]"
      exit 1
      ;;
  esac
}

main "$@"
