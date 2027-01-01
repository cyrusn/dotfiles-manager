#!/bin/bash
set -euo pipefail

# Resolve real path even when invoked through ~/.local/bin/dfm symlink
SOURCE="${BASH_SOURCE[0]}"
while [ -L "$SOURCE" ]; do
  DIR="$(cd -P "$(dirname "$SOURCE")" && pwd)"
  SOURCE="$(readlink "$SOURCE")"
  [[ "$SOURCE" != /* ]] && SOURCE="$DIR/$SOURCE"
done
ROOT_DIR="$(cd -P "$(dirname "$SOURCE")" && pwd)"

# shellcheck disable=SC1091
source "$ROOT_DIR/lib/common.sh"
load_dfm_settings "$ROOT_DIR"
ensure_brew_in_path

run_managers() {
  local action="$1"
  local target="${2:-all}"

  if [ "$target" != "all" ]; then
    local mgr_script="$ROOT_DIR/managers/${target}.sh"
    if [ ! -f "$mgr_script" ]; then
      echo "Error: manager '$target' not found at $mgr_script" >&2
      exit 1
    fi
    bash "$mgr_script" "$action"
    return $?
  fi

  local failed=0
  for mgr in $ENABLED_MANAGERS; do
    local mgr_script="$ROOT_DIR/managers/${mgr}.sh"
    if [ ! -f "$mgr_script" ]; then
      echo "Warning: manager '$mgr' not found; skipping." >&2
      continue
    fi
    echo ">>> [$mgr] $action"
    if ! bash "$mgr_script" "$action"; then
      echo "Warning: [$mgr] $action failed; continuing." >&2
      failed=1
    fi
  done
  return "$failed"
}

restore_target() {
  local target="${1:-all}"
  case "$target" in
    dotfiles)
      echo ">>> Restoring dotfiles symlinks ($BACKUP_DIR -> ~)..."
      bash "$ROOT_DIR/core/install_dotfiles.sh"
      ;;
    repos)
      echo ">>> Restoring standalone GitHub repos..."
      bash "$ROOT_DIR/core/install_repos.sh"
      ;;
    all)
      if command -v brew >/dev/null 2>&1 && [[ " $ENABLED_MANAGERS " == *" brew "* ]]; then
        echo ">>> [brew] restore"
        bash "$ROOT_DIR/managers/brew.sh" restore || echo "Warning: [brew] restore failed; continuing." >&2
      fi

      echo ">>> Restoring dotfiles symlinks ($BACKUP_DIR -> ~)..."
      bash "$ROOT_DIR/core/install_dotfiles.sh"

      echo ">>> Restoring standalone GitHub repos..."
      bash "$ROOT_DIR/core/install_repos.sh"

      for mgr in $ENABLED_MANAGERS; do
        [ "$mgr" = "brew" ] && continue
        local mgr_script="$ROOT_DIR/managers/${mgr}.sh"
        [ -f "$mgr_script" ] || continue
        echo ">>> [$mgr] restore"
        bash "$mgr_script" restore || echo "Warning: [$mgr] restore failed; continuing." >&2
      done

      if [ -f "$ROOT_DIR/user_scripts/setup.sh" ]; then
        echo ">>> Running user_scripts/setup.sh..."
        bash "$ROOT_DIR/user_scripts/setup.sh"
      fi
      ;;
    *)
      run_managers restore "$target"
      ;;
  esac
}

snapshot_github_repos() {
  [ -f "$GITHUB_MANIFEST" ] || return 0
  command -v rsync >/dev/null 2>&1 || { echo "Warning: rsync not found; skipping snapshots." >&2; return 0; }

  while IFS= read -r line || [ -n "$line" ]; do
    [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]] && continue
    read -r rel_path _ <<< "$line"
    local repo_dir="$HOME/$rel_path"
    [ -d "$repo_dir" ] || continue

    local snap_dir="$SNAPSHOTS_DIR/$rel_path"
    mkdir -p "$snap_dir"
    rsync -a --delete --exclude='.git' "$repo_dir/" "$snap_dir/"
    echo "Snapshot updated: $snap_dir"
  done < "$GITHUB_MANIFEST"
}

show_status() {
  echo "=== Settings ==="
  echo "  BACKUP_DIR:       $BACKUP_DIR"
  echo "  APPS_DIR:         $APPS_DIR"
  echo "  SNAPSHOTS_DIR:    $SNAPSHOTS_DIR"
  echo "  GITHUB_MANIFEST:  $GITHUB_MANIFEST"
  echo "  ENABLED_MANAGERS: $ENABLED_MANAGERS"
  echo ""
  echo "=== Package Managers ==="
  for mgr in $ENABLED_MANAGERS; do
    local mgr_script="$ROOT_DIR/managers/${mgr}.sh"
    if [ -f "$mgr_script" ]; then
      printf "  %-10s %s\n" "$mgr" "$(bash "$mgr_script" status)"
    else
      printf "  %-10s missing\n" "$mgr"
    fi
  done
}

preview_action() {
  local action="${1:-}"
  case "$action" in
    tree)
      echo "=== Dotfiles Tree Preview ($BACKUP_DIR) ==="
      bash "$ROOT_DIR/core/manage_backup.sh" status | head -n 30
      ;;
    dump|update)
      echo "=== $action ($ENABLED_MANAGERS) ==="
      show_status
      echo ""
      echo "=== Saved Lists ($APPS_DIR) ==="
      ls -lh "$APPS_DIR" 2>/dev/null || echo "(empty)"
      ;;
    restore|setup)
      echo "=== $action ==="
      echo "Restores: dotfiles symlinks + GitHub repos + saved package lists"
      echo ""
      show_status
      ;;
    repos|snapshot)
      echo "=== GitHub Repos ($GITHUB_MANIFEST) ==="
      if [ -f "$GITHUB_MANIFEST" ]; then
        cat "$GITHUB_MANIFEST"
      else
        echo "(not found)"
      fi
      echo ""
      echo "=== Snapshots ($SNAPSHOTS_DIR) ==="
      ls -la "$SNAPSHOTS_DIR" 2>/dev/null || echo "(none yet)"
      ;;
    status)
      show_status
      ;;
  esac
}

interactive_menu() {
  require_cmd_hint fzf || exit 1

  while true; do
    local choice
    choice="$(printf '%s\n' \
      "tree      - Manage dotfiles & folders tree (Sync folder)" \
      "dump      - Dump all enabled app/package lists to $APPS_DIR" \
      "update    - Upgrade all enabled apps & dump lists" \
      "restore   - Restore dotfiles symlinks, GitHub repos & saved apps" \
      "repos     - Clone / pull standalone GitHub config repos" \
      "snapshot  - Snapshot GitHub config repos to $SNAPSHOTS_DIR" \
      "setup     - First-time machine bootstrap (Homebrew, deps, links & restore)" \
      "status    - Show current settings & manager status" \
      | fzf --disabled --height=70% --reverse \
          --preview="bash \"$ROOT_DIR/dfm\" _preview {1}" \
          --preview-window="right:55%:wrap" \
          --bind='j:down,k:up,p:toggle-preview,?:toggle-preview,q:abort,esc:abort' \
          --header="j/k: move | p: toggle preview | Enter: run | q: quit" \
          --prompt="dfm> " \
      | awk '{print $1}')" || break

    [ -z "$choice" ] && break

    case "$choice" in
      tree)     bash "$ROOT_DIR/core/manage_backup.sh" ;;
      dump)     run_managers dump all ;;
      update)   run_managers update all ;;
      restore)  restore_target all ;;
      repos)    bash "$ROOT_DIR/core/install_repos.sh" ;;
      snapshot) snapshot_github_repos ;;
      setup)    bash "$ROOT_DIR/core/install.sh" ;;
      status)   show_status; printf "\nPress Enter to continue..."; read -r _ ;;
    esac
  done
}

usage() {
  cat <<EOF
Usage: dfm [command] [args]

Commands:
  (no args)                      Open interactive menu
  setup                          First-time machine bootstrap (brew, deps, links & restore)
  tree                           Open dotfiles & folders tree manager
  dump [mgr|all]                 Dump installed package lists (default: all)
  update [mgr|all]               Upgrade packages and dump lists (default: all)
  restore [all|dotfiles|repos|mgr]
                                 Restore dotfiles symlinks, GitHub repos & packages (default: all)
  repos                          Clone/update standalone GitHub config repos
  snapshot                       Snapshot GitHub config repos to SNAPSHOTS_DIR
  status                         Show settings and package manager status
EOF
}

main() {
  local cmd="${1:-}"
  case "$cmd" in
    "")       interactive_menu ;;
    setup)    bash "$ROOT_DIR/core/install.sh" ;;
    tree)     bash "$ROOT_DIR/core/manage_backup.sh" "${2:-}" ;;
    dump)     run_managers dump "${2:-all}" ;;
    update)   run_managers update "${2:-all}" ;;
    restore)  restore_target "${2:-all}" ;;
    repos)    bash "$ROOT_DIR/core/install_repos.sh" ;;
    snapshot) snapshot_github_repos ;;
    status)   show_status ;;
    _preview) preview_action "${2:-}" ;;
    -h|--help|help) usage ;;
    *)        echo "Unknown command: $cmd" >&2; usage; exit 1 ;;
  esac
}

main "$@"
