#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/common.sh"
load_dfm_settings "$SCRIPT_DIR"
DOTFILES_DIR="$BACKUP_DIR"
EXPANDED_FILE=""
PENDING_FILE=""
trap 'rm -f "${EXPANDED_FILE:-}" "${PENDING_FILE:-}"' EXIT

require_cmd() {
  require_cmd_hint "$1" || exit 1
}

render_tree_py() {
  local expanded_file="$1"
  local pending_file="$2"

  python3 - "$HOME" "$DOTFILES_DIR" "$GITHUB_MANIFEST" "$expanded_file" "$pending_file" <<'PY'
import os
import sys

home, dotfiles_dir, manifest_path, expanded_path, pending_path = sys.argv[1:6]

EXCLUDED_HOME = {
    ".", "..", ".DS_Store", ".Trash", "Dropbox", ".terminal_settings",
    "Library", "Applications", "Desktop", "Documents", "Downloads",
    "Movies", "Music", "Pictures", "Public", ".git",
}

github_repos = set()
if os.path.isfile(manifest_path):
    with open(manifest_path, "r", encoding="utf-8") as f:
        for line in f:
            s = line.strip()
            if not s or s.startswith("#"):
                continue
            parts = s.split()
            if parts:
                github_repos.add(parts[0].rstrip("/"))

expanded = set()
if os.path.isfile(expanded_path):
    with open(expanded_path, "r", encoding="utf-8") as f:
        for line in f:
            s = line.strip()
            if s:
                expanded.add(s)

pending = {}
if os.path.isfile(pending_path):
    with open(pending_path, "r", encoding="utf-8") as f:
        for line in f:
            s = line.rstrip("\n")
            if "|" in s:
                st, rel = s.split("|", 1)
                pending[rel] = st

def list_children(rel_dir):
    names = set()
    df_dir = os.path.join(dotfiles_dir, rel_dir) if rel_dir else dotfiles_dir
    hm_dir = os.path.join(home, rel_dir) if rel_dir else home

    if os.path.isdir(df_dir):
        try:
            for name in os.listdir(df_dir):
                if name in {".", "..", ".DS_Store", ".git"}:
                    continue
                if not rel_dir and name in EXCLUDED_HOME:
                    continue
                rel = f"{rel_dir}/{name}" if rel_dir else name
                if rel in github_repos:
                    continue
                names.add(name)
        except OSError:
            pass

    if os.path.isdir(hm_dir):
        try:
            for name in os.listdir(hm_dir):
                if name in {".", "..", ".DS_Store", ".git"}:
                    continue
                if not rel_dir and name in EXCLUDED_HOME:
                    continue
                rel = f"{rel_dir}/{name}" if rel_dir else name
                if rel in github_repos:
                    continue
                df_path = os.path.join(dotfiles_dir, rel)
                hm_path = os.path.join(home, rel)
                if not os.path.lexists(df_path) and os.path.islink(hm_path):
                    continue
                names.add(name)
        except OSError:
            pass

    return sorted(names, key=str.lower)

def render(rel_dir="", prefix=""):
    names = list_children(rel_dir)
    total = len(names)
    for idx, name in enumerate(names, 1):
        rel = f"{rel_dir}/{name}" if rel_dir else name
        if rel_dir:
            if idx == total:
                branch = "└── "
                child_prefix = prefix + "    "
            else:
                branch = "├── "
                child_prefix = prefix + "│   "
        else:
            branch = ""
            child_prefix = ""

        df_path = os.path.join(dotfiles_dir, rel)
        hm_path = os.path.join(home, rel)

        DIM_GRAY = "\033[90m"
        BRIGHT_BLUE = "\033[96m"
        LIGHT_GRAY = "\033[37m"
        ITALIC_RED = "\033[3;91m"
        DIR_BLUE = "\033[94m"
        RESET = "\033[0m"

        if rel == ".config":
            badge = "[Dir] "
            color = DIR_BLUE
        else:
            cur = "ON" if os.path.lexists(df_path) else "OFF"
            pend = pending.get(rel)
            if pend == "ON":
                badge = "[*ON] "
                color = ITALIC_RED
            elif pend == "OFF":
                badge = "[*Off]"
                color = ITALIC_RED
            elif cur == "ON":
                badge = "[ON]  "
                color = BRIGHT_BLUE
            else:
                badge = "[Off] "
                color = LIGHT_GRAY

        is_dir = os.path.isdir(df_path) or os.path.isdir(hm_path)
        if is_dir:
            suffix = "/"
            icon = " " if rel in expanded else " "
        else:
            suffix = ""
            icon = "  "

        tree_part = f"{DIM_GRAY}{prefix}{branch}{RESET}" if (prefix or branch) else ""
        print(f"{tree_part}{color}{badge} {icon}~/{rel}{suffix}{RESET}")

        if is_dir and rel in expanded:
            render(rel, child_prefix)

render()
PY
}

is_expanded() {
  local rel="$1"
  local expanded_file="$2"
  [ -f "$expanded_file" ] && grep -qxF "$rel" "$expanded_file"
}

get_pending_state() {
  local rel="$1"
  local pending_file="$2"
  [ -f "$pending_file" ] || return 1
  local match
  match="$(grep -F "|$rel" "$pending_file" | grep -E "^(ON|OFF)\|${rel}$" | tail -n 1 || true)"
  if [ -n "$match" ]; then
    echo "${match%%|*}"
    return 0
  fi
  return 1
}

set_pending_toggle() {
  local rel="$1"
  local pending_file="$2"
  [ "$rel" = ".config" ] && return 0

  local current="OFF"
  [ -e "$DOTFILES_DIR/$rel" ] && current="ON"

  local pending=""
  pending="$(get_pending_state "$rel" "$pending_file" || true)"

  if [ -f "$pending_file" ]; then
    local tmp
    tmp="$(grep -vE "^(ON|OFF)\|${rel}$" "$pending_file" || true)"
    printf '%s\n' "$tmp" | sed '/^$/d' > "$pending_file"
  fi

  if [ -z "$pending" ]; then
    if [ "$current" = "ON" ]; then
      echo "OFF|$rel" >> "$pending_file"
    else
      echo "ON|$rel" >> "$pending_file"
    fi
  fi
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

extract_rel_path() {
  local line="$1"
  local path="${line#*~/}"
  echo "${path%/}"
}

fold_dir_and_children() {
  local target="$1"
  local expanded_file="$2"
  [ -f "$expanded_file" ] || return 0
  local tmp
  tmp="$(grep -v -E "^${target}(/|$)" "$expanded_file" || true)"
  printf '%s\n' "$tmp" | sed '/^$/d' > "$expanded_file"
}

toggle_ui() {
  require_cmd fzf
  require_cmd stow
  require_cmd python3

  EXPANDED_FILE="$(mktemp)"
  PENDING_FILE="$(mktemp)"

  : > "$EXPANDED_FILE"

  local focus_rel=""
  local focus_offset=0

  while true; do
    local items pending_count pos=1
    items="$(render_tree_py "$EXPANDED_FILE" "$PENDING_FILE")"
    if [ -z "$items" ]; then
      echo "No eligible items found in ~/ or ~/.config/."
      return 0
    fi

    if [ -n "$focus_rel" ]; then
      local found_pos
      found_pos="$(printf '%s\n' "$items" | sed $'s/\x1b\\[[0-9;]*m//g' | grep -n -m1 -E "~/$(printf '%s' "$focus_rel" | sed 's/[.[\\*^$+?(){}|]/\\&/g')/?$" | cut -d: -f1 || true)"
      if [ -n "$found_pos" ]; then
        pos=$((found_pos + focus_offset))
      fi
    fi
    focus_offset=0

    pending_count="$(wc -l < "$PENDING_FILE" | tr -d ' ')"

    local fzf_out key selected_line
    fzf_out="$(printf '%s\n' "$items" | fzf \
      --ansi \
      --disabled \
      --no-multi \
      --height=80% \
      --reverse \
      --preview="bash \"$SCRIPT_DIR/core/manage_backup.sh\" _preview {}" \
      --preview-window="right:45%:wrap:hidden" \
      --expect=space,w,l,right,h,left \
      --bind="load:pos($pos),j:down,k:up,ctrl-d:half-page-down,ctrl-u:half-page-up,ctrl-f:page-down,ctrl-b:page-up,g:first,G:last,p:toggle-preview,?:toggle-preview,enter:ignore,q:abort,esc:abort" \
      --header="Pending: $pending_count | j/k: move | l/→: unfold | h/←: fold | Space: toggle | p: preview | w: save | q: quit" \
      --prompt="Backup Tree> ")" || break

    key="$(printf '%s\n' "$fzf_out" | sed -n '1p')"
    selected_line="$(printf '%s\n' "$fzf_out" | sed -n '2p')"

    local rel=""
    if [ -n "$selected_line" ]; then
      rel="$(extract_rel_path "$selected_line")"
    fi

    case "$key" in
      space)
        [ -z "$rel" ] && continue
        set_pending_toggle "$rel" "$PENDING_FILE"
        focus_rel="$rel"
        ;;
      l|right)
        [ -z "$rel" ] && continue
        if [ -d "$HOME/$rel" ] || [ -d "$DOTFILES_DIR/$rel" ]; then
          if is_expanded "$rel" "$EXPANDED_FILE"; then
            focus_rel="$rel"
            focus_offset=1
          else
            echo "$rel" >> "$EXPANDED_FILE"
            focus_rel="$rel"
          fi
        fi
        ;;
      h|left)
        [ -z "$rel" ] && continue
        if is_expanded "$rel" "$EXPANDED_FILE"; then
          fold_dir_and_children "$rel" "$EXPANDED_FILE"
          focus_rel="$rel"
        else
          local parent
          parent="$(dirname "$rel")"
          if [ "$parent" != "." ]; then
            focus_rel="$parent"
          else
            focus_rel="$rel"
          fi
        fi
        ;;
      w)
        if [ ! -s "$PENDING_FILE" ]; then
          echo "No pending changes to save."
          continue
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
          fi
        done < "$PENDING_FILE"

        if [ "$need_stow" -eq 1 ]; then
          pushd "$DOTFILES_DIR" >/dev/null
          stow -t ~ .
          popd >/dev/null
        fi
        : > "$PENDING_FILE"
        focus_rel="$rel"
        ;;
      *)
        break
        ;;
    esac
  done
}

preview_item() {
  local raw="${1:-}"
  local clean rel target
  clean="$(printf '%s' "$raw" | sed $'s/\x1b\\[[0-9;]*m//g')"
  rel="$(extract_rel_path "$clean")"
  [ -z "$rel" ] && return 0

  if [ -e "$DOTFILES_DIR/$rel" ]; then
    target="$DOTFILES_DIR/$rel"
    echo "Backup: $target"
  else
    target="$HOME/$rel"
    echo "Local:  $target"
  fi
  [ -L "$HOME/$rel" ] && echo "Link:   ~/$rel -> $(readlink "$HOME/$rel")"
  echo "----------------------------------------"
  if [ -d "$target" ]; then
    ls -la "$target" | head -n 35
  elif [ -f "$target" ]; then
    head -n 45 "$target"
  fi
}

show_status() {
  local exp_tmp pend_tmp
  exp_tmp="$(mktemp)"
  pend_tmp="$(mktemp)"
  : > "$exp_tmp"
  render_tree_py "$exp_tmp" "$pend_tmp"
  rm -f "$exp_tmp" "$pend_tmp"
}

main() {
  local action="${1:-toggle}"
  case "$action" in
    toggle)
      toggle_ui
      ;;
    status)
      show_status
      ;;
    _preview)
      preview_item "${2:-}"
      ;;
    *)
      echo "Usage: $(basename "$0") [toggle|status]"
      exit 1
      ;;
  esac
}

main "$@"
