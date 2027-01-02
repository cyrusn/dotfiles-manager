#!/bin/bash
set -euo pipefail

# Resolve real path even when invoked through symlinks (~/.local/bin/dfm or Homebrew bin)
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

get_version() {
  local ver=""
  if [ -f "$ROOT_DIR/VERSION" ]; then
    ver="$(tr -d '[:space:]' < "$ROOT_DIR/VERSION")"
  elif command -v git >/dev/null 2>&1 && [ -d "$ROOT_DIR/.git" ]; then
    ver="$(git -C "$ROOT_DIR" describe --tags --abbrev=0 2>/dev/null || true)"
    ver="${ver#v}"
  fi
  echo "${ver:-unknown}"
}

show_version() {
  echo "dfm v$(get_version)"
}

resolve_manager_script() {
  local name="$1"
  if [ -f "$BACKUP_ROOT/managers/${name}.sh" ]; then
    echo "$BACKUP_ROOT/managers/${name}.sh"
  elif [ -f "$DFM_CONFIG_DIR/managers/${name}.sh" ]; then
    echo "$DFM_CONFIG_DIR/managers/${name}.sh"
  elif [ -f "$ROOT_DIR/managers/${name}.sh" ]; then
    echo "$ROOT_DIR/managers/${name}.sh"
  fi
}

normalize_backup_path() {
  local p="$1"
  if [ "$p" = "~" ]; then
    p="$HOME"
  elif [[ "$p" == "~/"* ]]; then
    p="$HOME/${p:2}"
  fi
  if [[ "$p" != /* ]]; then
    p="$PWD/$p"
  fi
  if command -v python3 >/dev/null 2>&1; then
    python3 -c 'import os, sys; print(os.path.abspath(sys.argv[1]))' "$p"
  else
    while [ "$p" != "/" ] && [[ "$p" == */ ]]; do
      p="${p%/}"
    done
    printf '%s\n' "$p"
  fi
}

format_settings_path() {
  local p="$1"
  local home_prefix="${HOME%/}/"
  if [[ "$p" == "$home_prefix"* ]]; then
    local rel="${p#"$home_prefix"}"
    local escaped
    escaped="$(printf '%s' "$rel" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\$/\\$/g; s/`/\\`/g')"
    printf '$HOME/%s\n' "$escaped"
  else
    local escaped
    escaped="$(printf '%s' "$p" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\$/\\$/g; s/`/\\`/g')"
    printf '%s\n' "$escaped"
  fi
}

write_settings_conf() {
  local resolved="$1"
  local formatted
  formatted="$(format_settings_path "$resolved")"
  mkdir -p "$DFM_CONFIG_DIR"
  cat > "$DFM_CONFIG_DIR/settings.conf" <<'EOF'
# dotfiles-manager (dfm) user settings
# Lives in ~/.config/dfm/settings.conf (managed by `dfm config`).

# Root directory where all backups and synced configs are stored:
#   dotfiles/         - Backed-up dotfiles & folders (GNU Stow root)
#   apps/             - Exported package lists (Brewfile, npm.txt, etc.)
#   repo_snapshots/   - Snapshots of standalone GitHub config repos
#   logs/             - Scheduled update logs
#   github_repos.txt  - Manifest of standalone GitHub config repos
#   setup.sh          - Optional personal setup script run after `dfm restore all`
#   managers/         - Optional custom package manager scripts
EOF
  printf 'BACKUP_ROOT="%s"\n' "$formatted" >> "$DFM_CONFIG_DIR/settings.conf"
}

ensure_backup_layout() {
  local root_path="$1"
  mkdir -p "$root_path"
  if [ ! -f "$root_path/github_repos.txt" ]; then
    cp "$ROOT_DIR/config/github_repos.example.txt" "$root_path/github_repos.txt"
    echo "Created $root_path/github_repos.txt"
  else
    echo "Exists:  $root_path/github_repos.txt"
  fi
}

configure_backup_path() {
  if [ "$#" -gt 1 ]; then
    echo "Usage: dfm config [backup_path]" >&2
    exit 1
  fi

  local old_backup_dir="$BACKUP_DIR"
  local raw_path="${1:-}"

  if [ -z "$raw_path" ]; then
    if [ -t 0 ]; then
      echo "Config file:         $DFM_CONFIG_DIR/settings.conf"
      echo "Current backup path: $BACKUP_ROOT"
      echo "Usage: dfm config <path>"
    else
      echo "$BACKUP_ROOT"
    fi
    return 0
  fi

  case "$raw_path" in
    *$'\n'*)
      echo "Error: backup path cannot contain newlines." >&2
      exit 1
      ;;
  esac

  local resolved
  resolved="$(normalize_backup_path "$raw_path")"

  if [ -z "$resolved" ] || [ "$resolved" = "/" ] || [ "$resolved" = "${HOME%/}" ]; then
    echo "Error: backup path must be a dedicated directory (not '/' or '$HOME')." >&2
    exit 1
  fi
  if [ -e "$resolved" ] && [ ! -d "$resolved" ]; then
    echo "Error: '$resolved' exists and is not a directory." >&2
    exit 1
  fi

  write_settings_conf "$resolved"
  echo "Saved backup path to $DFM_CONFIG_DIR/settings.conf"
  ensure_backup_layout "$resolved"

  load_dfm_settings "$ROOT_DIR"
  echo "  BACKUP_ROOT:     $BACKUP_ROOT"
  echo "  dotfiles:        $BACKUP_DIR"
  echo "  apps:            $APPS_DIR"
  echo "  repo_snapshots:  $SNAPSHOTS_DIR"
  echo "  logs:            $LOGS_DIR"
  echo "  github_repos:    $GITHUB_MANIFEST"

  if [ -f "$DFM_CONFIG_DIR/github_repos.txt" ] && [ "$GITHUB_MANIFEST" != "$DFM_CONFIG_DIR/github_repos.txt" ]; then
    echo "Note: legacy $DFM_CONFIG_DIR/github_repos.txt still exists; dfm now uses $GITHUB_MANIFEST."
  fi

  if command -v python3 >/dev/null 2>&1 && [ -f "$ROOT_DIR/core/symlinks.py" ]; then
    if [ "$old_backup_dir" != "$BACKUP_DIR" ]; then
      python3 "$ROOT_DIR/core/symlinks.py" fix --old-backup "$old_backup_dir" --quiet-ok || true
    else
      python3 "$ROOT_DIR/core/symlinks.py" fix --quiet-ok || true
    fi
  fi
}

fix_symlinks() {
  require_cmd_hint python3 || exit 1
  python3 "$ROOT_DIR/core/symlinks.py" fix "$@"
}

init_config() {
  if [ "$#" -gt 1 ]; then
    echo "Usage: dfm init [backup_path]" >&2
    exit 1
  fi
  if [ -n "${1:-}" ]; then
    configure_backup_path "$1"
    return $?
  fi

  mkdir -p "$DFM_CONFIG_DIR"
  if [ ! -f "$DFM_CONFIG_DIR/settings.conf" ]; then
    cp "$ROOT_DIR/config/settings.example.conf" "$DFM_CONFIG_DIR/settings.conf"
    echo "Created $DFM_CONFIG_DIR/settings.conf"
  else
    echo "Exists:  $DFM_CONFIG_DIR/settings.conf"
  fi
  load_dfm_settings "$ROOT_DIR"
  ensure_backup_layout "$BACKUP_ROOT"
}

run_managers() {
  local action="$1"
  local target="${2:-all}"

  if [ "$target" != "all" ]; then
    local mgr_script
    mgr_script="$(resolve_manager_script "$target")"
    if [ -z "$mgr_script" ]; then
      echo "Error: manager '$target' not found." >&2
      exit 1
    fi
    bash "$mgr_script" "$action"
    return $?
  fi

  local failed=0
  for mgr in $ENABLED_MANAGERS; do
    local mgr_script
    mgr_script="$(resolve_manager_script "$mgr")"
    if [ -z "$mgr_script" ]; then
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
    dotfiles|symlink|symlinks)
      echo ">>> Restoring dotfiles symlinks ($BACKUP_DIR -> ~)..."
      bash "$ROOT_DIR/core/install_dotfiles.sh"
      ;;
    repos)
      echo ">>> Restoring standalone GitHub repos..."
      bash "$ROOT_DIR/core/install_repos.sh"
      ;;
    all)
      if command -v brew >/dev/null 2>&1 && [[ " $ENABLED_MANAGERS " == *" brew "* ]]; then
        local brew_script
        brew_script="$(resolve_manager_script brew)"
        if [ -n "$brew_script" ]; then
          echo ">>> [brew] restore"
          bash "$brew_script" restore || echo "Warning: [brew] restore failed; continuing." >&2
        fi
      fi

      echo ">>> Restoring dotfiles symlinks ($BACKUP_DIR -> ~)..."
      bash "$ROOT_DIR/core/install_dotfiles.sh"

      echo ">>> Restoring standalone GitHub repos..."
      bash "$ROOT_DIR/core/install_repos.sh"

      for mgr in $ENABLED_MANAGERS; do
        [ "$mgr" = "brew" ] && continue
        local mgr_script
        mgr_script="$(resolve_manager_script "$mgr")"
        [ -n "$mgr_script" ] || continue
        echo ">>> [$mgr] restore"
        bash "$mgr_script" restore || echo "Warning: [$mgr] restore failed; continuing." >&2
      done

      if [ -f "$USER_SETUP_SCRIPT" ]; then
        echo ">>> Running $USER_SETUP_SCRIPT..."
        bash "$USER_SETUP_SCRIPT"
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

manage_repos() {
  if [ "${1:-}" = "snapshot" ]; then
    snapshot_github_repos
    return $?
  fi
  if command -v python3 >/dev/null 2>&1 && [ -f "$ROOT_DIR/core/repos.py" ]; then
    python3 "$ROOT_DIR/core/repos.py" "$@"
  elif [ "$#" -eq 0 ] || [ "${1:-}" = "sync" ]; then
    bash "$ROOT_DIR/core/install_repos.sh"
  else
    require_cmd_hint python3 || exit 1
  fi
}

show_status() {
  local settings_file="$DFM_CONFIG_DIR/settings.conf"
  if [ ! -f "$settings_file" ] && [ -f "$SCRIPT_DIR/config/settings.conf" ]; then
    settings_file="$SCRIPT_DIR/config/settings.conf (legacy fallback)"
  elif [ ! -f "$settings_file" ]; then
    settings_file="$settings_file (not created; using defaults)"
  fi
  local root_note="" backup_note="" manifest_note=""
  [ -d "$BACKUP_ROOT" ] || root_note=" (missing!)"
  [ -d "$BACKUP_DIR" ] || backup_note=" (missing!)"
  [ -f "$GITHUB_MANIFEST" ] || manifest_note=" (missing!)"

  echo "=== Settings & Backup Paths ==="
  echo "  SETTINGS_FILE:    $settings_file"
  echo "  DFM_CONFIG_DIR:   $DFM_CONFIG_DIR"
  echo "  BACKUP_ROOT:      $BACKUP_ROOT$root_note"
  echo "  BACKUP_DIR:       $BACKUP_DIR$backup_note"
  echo "  APPS_DIR:         $APPS_DIR"
  echo "  SNAPSHOTS_DIR:    $SNAPSHOTS_DIR"
  echo "  LOGS_DIR:         $LOGS_DIR"
  echo "  GITHUB_MANIFEST:  $GITHUB_MANIFEST$manifest_note"
  echo "  ENABLED_MANAGERS: $ENABLED_MANAGERS"
  echo ""
  echo "=== Package Managers ==="
  for mgr in $ENABLED_MANAGERS; do
    local mgr_script
    mgr_script="$(resolve_manager_script "$mgr")"
    if [ -n "$mgr_script" ]; then
      printf "  %-10s %s\n" "$mgr" "$(bash "$mgr_script" status)"
    else
      printf "  %-10s missing\n" "$mgr"
    fi
  done

  if command -v python3 >/dev/null 2>&1 && [ -f "$ROOT_DIR/core/repos.py" ]; then
    echo ""
    echo "=== Standalone GitHub Repos ==="
    python3 "$ROOT_DIR/core/repos.py" list --compact
  fi

  if command -v python3 >/dev/null 2>&1 && [ -f "$ROOT_DIR/core/symlinks.py" ]; then
    python3 "$ROOT_DIR/core/symlinks.py" status
  else
    local broken_links
    broken_links="$(find "$HOME" "$HOME/.config" -maxdepth 2 -type l ! -exec test -e {} \; -print 2>/dev/null | sort -u || true)"
    if [ -n "$broken_links" ]; then
      echo ""
      echo "=== Broken Symlinks (Warning) ==="
      printf '%s\n' "$broken_links" | sed 's/^/  /'
    fi
  fi
}

parse_weekday() {
  local raw
  raw="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
  case "$raw" in
    0|7|sun|sunday)    echo 0 ;;
    1|mon|monday)      echo 1 ;;
    2|tue|tuesday)     echo 2 ;;
    3|wed|wednesday)   echo 3 ;;
    4|thu|thursday)    echo 4 ;;
    5|fri|friday)      echo 5 ;;
    6|sat|saturday)    echo 6 ;;
    *) return 1 ;;
  esac
}

weekday_name() {
  case "$1" in
    0) echo "Sunday" ;;
    1) echo "Monday" ;;
    2) echo "Tuesday" ;;
    3) echo "Wednesday" ;;
    4) echo "Thursday" ;;
    5) echo "Friday" ;;
    6) echo "Saturday" ;;
  esac
}

parse_time() {
  local raw="$1"
  if [[ ! "$raw" =~ ^([0-9]{1,2}):([0-9]{2})$ ]]; then
    return 1
  fi
  local h=$((10#${BASH_REMATCH[1]}))
  local m=$((10#${BASH_REMATCH[2]}))
  if [ "$h" -gt 23 ] || [ "$m" -gt 59 ]; then
    return 1
  fi
  printf '%d %d\n' "$h" "$m"
}

manage_schedule() {
  local sub="${1:-}"
  local arg1="${2:-}"
  local arg2="${3:-}"
  local self_bin
  self_bin="$(command -v dfm 2>/dev/null || echo "$ROOT_DIR/dfm")"

  [ -z "$sub" ] && sub="status"

  local weekday="0" hour="10" minute="0"
  if [ "$sub" = "weekly" ] || [ "$sub" = "daily" ]; then
    local day_raw="" time_raw=""
    if [ "$sub" = "weekly" ]; then
      if [[ "$arg1" =~ ^[0-9]{1,2}:[0-9]{2}$ ]] && [ -z "$arg2" ]; then
        time_raw="$arg1"
      else
        day_raw="$arg1"
        time_raw="$arg2"
      fi
      if [ -z "$day_raw" ] && [ -z "$time_raw" ] && [ -t 0 ]; then
        read -r -p "Day of week (sun..sat or 0-6) [sun]: " day_raw
      fi
      if [ -n "$day_raw" ]; then
        if ! weekday="$(parse_weekday "$day_raw")"; then
          echo "Error: invalid day '$day_raw'. Use sun..sat or 0-6." >&2
          exit 1
        fi
      fi
    else
      time_raw="$arg1"
    fi

    if [ -z "$time_raw" ] && [ -t 0 ]; then
      read -r -p "Time (24h HH:MM) [10:00]: " time_raw
    fi
    if [ -n "$time_raw" ]; then
      local parsed_hm
      if ! parsed_hm="$(parse_time "$time_raw")"; then
        echo "Error: invalid time '$time_raw'. Use HH:MM (00:00-23:59)." >&2
        exit 1
      fi
      read -r hour minute <<< "$parsed_hm"
    fi
  fi

  local time_fmt sched_desc
  time_fmt="$(printf '%02d:%02d' "$hour" "$minute")"
  if [ "$sub" = "weekly" ]; then
    sched_desc="$(weekday_name "$weekday") $time_fmt"
  else
    sched_desc="$time_fmt"
  fi

  if is_macos; then
    local label="com.dfm.scheduled-update"
    local plist="$HOME/Library/LaunchAgents/${label}.plist"
    local log_file="$HOME/Library/Logs/dfm-update.log"
    case "$sub" in
      status)
        if [ -f "$plist" ]; then
          echo "Scheduled (launchd): $plist"
          launchctl list "$label" 2>/dev/null || echo "(not currently loaded)"
        else
          echo "No dfm launchd schedule configured."
        fi
        ;;
      weekly|daily)
        mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
        local weekday_xml=""
        [ "$sub" = "weekly" ] && weekday_xml=$'        <key>Weekday</key>\n        <integer>'"${weekday}"'</integer>'
        cat > "$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>${label}</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/bash</string>
        <string>${self_bin}</string>
        <string>schedule</string>
        <string>run</string>
    </array>
    <key>StartCalendarInterval</key>
    <dict>
${weekday_xml}
        <key>Hour</key>
        <integer>${hour}</integer>
        <key>Minute</key>
        <integer>${minute}</integer>
    </dict>
    <key>StandardOutPath</key>
    <string>${log_file}</string>
    <key>StandardErrorPath</key>
    <string>${log_file}</string>
</dict>
</plist>
EOF
        launchctl unload "$plist" 2>/dev/null || true
        launchctl load "$plist"
        echo "Enabled $sub schedule ($sched_desc) via $plist"
        ;;
      off)
        if [ -f "$plist" ]; then
          launchctl unload "$plist" 2>/dev/null || true
          rm -f "$plist"
          echo "Disabled and removed $plist"
        else
          echo "No schedule to remove."
        fi
        ;;
      run)
        bash "$ROOT_DIR/core/scheduled_update.sh"
        ;;
      *)
        echo "Usage: dfm schedule [status|weekly [day] [HH:MM]|daily [HH:MM]|off|run]" >&2
        exit 1
        ;;
    esac
  else
    local tag="# dfm-scheduled-update"
    local cur_cron
    cur_cron="$(crontab -l 2>/dev/null || true)"
    case "$sub" in
      status)
        printf '%s\n' "$cur_cron" | grep "$tag" || echo "No dfm cron schedule configured."
        ;;
      weekly)
        { printf '%s\n' "$cur_cron" | grep -v "$tag" || true; echo "${minute} ${hour} * * ${weekday} /bin/bash \"$self_bin\" schedule run $tag"; } | crontab -
        echo "Enabled weekly cron schedule ($sched_desc)."
        ;;
      daily)
        { printf '%s\n' "$cur_cron" | grep -v "$tag" || true; echo "${minute} ${hour} * * * /bin/bash \"$self_bin\" schedule run $tag"; } | crontab -
        echo "Enabled daily cron schedule ($sched_desc)."
        ;;
      off)
        { printf '%s\n' "$cur_cron" | grep -v "$tag" || true; } | crontab -
        echo "Disabled dfm cron schedule."
        ;;
      run)
        bash "$ROOT_DIR/core/scheduled_update.sh"
        ;;
      *)
        echo "Usage: dfm schedule [status|weekly [day] [HH:MM]|daily [HH:MM]|off|run]" >&2
        exit 1
        ;;
    esac
  fi
}

usage() {
  local ver cfg_path bkp_path
  ver="$(get_version)"
  cfg_path="${DFM_CONFIG_DIR/#$HOME/~}/settings.conf"
  bkp_path="${BACKUP_ROOT/#$HOME/~}"

  cat <<EOF
dfm v${ver}
Config: ${cfg_path}
Backup: ${bkp_path}

Usage: dfm <command> [args]

Commands:
  config [path]                  Show or set backup path in ~/.config/dfm/settings.conf
  init [path]                    Initialize settings.conf and <BACKUP_ROOT>/github_repos.txt
  setup [path]                   First-time machine bootstrap (brew, deps, links & restore)
  tree                           Open dotfiles & folders tree manager
  dump [mgr|all]                 Dump installed package lists (default: all)
  update [mgr|all]               Upgrade packages and dump lists (default: all)
  restore [all|dotfiles|repos|mgr]
                                 Restore dotfiles symlinks, GitHub repos & packages (default: all)
  repos [add <url|dir> [path]|list|rm <target>|sync]
                                 Manage standalone GitHub config repos (default: sync)
  snapshot                       Snapshot GitHub config repos to SNAPSHOTS_DIR
  fix                            Check and interactively fix dead or mismatched symlinks
  schedule [status|weekly [day] [HH:MM]|daily [HH:MM]|off|run]
                                 Manage automatic scheduled updates
  status                         Show settings and package manager status
  -v, --version                  Show dfm version
  -h, --help                     Show this help message
EOF
}

main() {
  local cmd="${1:-}"
  case "$cmd" in
    -v|--version|version) show_version; return 0 ;;
    ""|-h|--help|help)    usage; return 0 ;;
  esac

  ensure_brew_in_path

  case "$cmd" in
    config)   shift; configure_backup_path "$@" ;;
    init)     shift; init_config "$@" ;;
    setup)    shift; bash "$ROOT_DIR/core/install.sh" "$@" ;;
    tree)     bash "$ROOT_DIR/core/manage_backup.sh" "${2:-}" ;;
    dump)     run_managers dump "${2:-all}" ;;
    update)   run_managers update "${2:-all}" ;;
    restore)  restore_target "${2:-all}" ;;
    repos)    shift; manage_repos "$@" ;;
    snapshot) snapshot_github_repos ;;
    fix)      shift; fix_symlinks "$@" ;;
    schedule) shift; manage_schedule "$@" ;;
    status)   show_status ;;
    *)        echo "Unknown command: $cmd" >&2; usage; exit 1 ;;
  esac
}

main "$@"
