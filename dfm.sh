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

interactive_menu() {
  require_cmd_hint fzf || exit 1

  while true; do
    local choice
    choice="$(printf '%s\n' \
      "tree      - Manage dotfiles & folders tree (Sync folder)" \
      "export    - Export all enabled app/package lists to $APPS_DIR" \
      "update    - Upgrade all enabled apps & dump lists" \
      "install   - Restore / install all saved apps & packages" \
      "repos     - Clone / pull standalone GitHub config repos" \
      "snapshot  - Snapshot GitHub config repos to $SNAPSHOTS_DIR" \
      "status    - Show current settings & manager status" \
      | fzf --disabled --height=40% --reverse \
          --bind='j:down,k:up,q:abort,esc:abort' \
          --header="j/k: move | Enter: run | q: quit" \
          --prompt="dfm> " \
      | awk '{print $1}')" || break

    [ -z "$choice" ] && break

    case "$choice" in
      tree)     bash "$ROOT_DIR/manage_backup.sh" ;;
      export)   run_managers export all ;;
      update)   run_managers update all ;;
      install)  run_managers install all ;;
      repos)    bash "$ROOT_DIR/install_repos.sh" ;;
      snapshot) snapshot_github_repos ;;
      status)   show_status; printf "\nPress Enter to continue..."; read -r _ ;;
    esac
  done
}

usage() {
  cat <<EOF
Usage: dfm [command] [args]

Commands:
  (no args)           Open interactive menu
  tree                Open dotfiles & folders tree manager
  export [mgr|all]    Export installed package lists (default: all)
  update [mgr|all]    Upgrade packages and dump lists (default: all)
  install [mgr|all]   Install saved package lists (default: all)
  repos               Clone/update standalone GitHub config repos
  snapshot            Snapshot GitHub config repos to SNAPSHOTS_DIR
  status              Show settings and package manager status
EOF
}

main() {
  local cmd="${1:-}"
  case "$cmd" in
    "")       interactive_menu ;;
    tree)     bash "$ROOT_DIR/manage_backup.sh" "${2:-}" ;;
    export)   run_managers export "${2:-all}" ;;
    update)   run_managers update "${2:-all}" ;;
    install)  run_managers install "${2:-all}" ;;
    repos)    bash "$ROOT_DIR/install_repos.sh" ;;
    snapshot) snapshot_github_repos ;;
    status)   show_status ;;
    -h|--help|help) usage ;;
    *)        echo "Unknown command: $cmd" >&2; usage; exit 1 ;;
  esac
}

main "$@"
