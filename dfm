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
  if [ -f "$DFM_CONFIG_DIR/managers/${name}.sh" ]; then
    echo "$DFM_CONFIG_DIR/managers/${name}.sh"
  elif [ -f "$ROOT_DIR/managers/${name}.sh" ]; then
    echo "$ROOT_DIR/managers/${name}.sh"
  fi
}

init_config() {
  mkdir -p "$DFM_CONFIG_DIR"
  if [ ! -f "$DFM_CONFIG_DIR/settings.conf" ]; then
    cp "$ROOT_DIR/config/settings.example.conf" "$DFM_CONFIG_DIR/settings.conf"
    echo "Created $DFM_CONFIG_DIR/settings.conf"
  else
    echo "Exists:  $DFM_CONFIG_DIR/settings.conf"
  fi
  if [ ! -f "$DFM_CONFIG_DIR/github_repos.txt" ]; then
    cp "$ROOT_DIR/config/github_repos.example.txt" "$DFM_CONFIG_DIR/github_repos.txt"
    echo "Created $DFM_CONFIG_DIR/github_repos.txt"
  else
    echo "Exists:  $DFM_CONFIG_DIR/github_repos.txt"
  fi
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

show_status() {
  local settings_file="$DFM_CONFIG_DIR/settings.conf"
  if [ ! -f "$settings_file" ] && [ -f "$SCRIPT_DIR/config/settings.conf" ]; then
    settings_file="$SCRIPT_DIR/config/settings.conf (legacy fallback)"
  elif [ ! -f "$settings_file" ]; then
    settings_file="$settings_file (not created; using defaults)"
  fi
  local backup_note="" manifest_note=""
  [ -d "$BACKUP_DIR" ] || backup_note=" (missing!)"
  [ -f "$GITHUB_MANIFEST" ] || manifest_note=" (missing!)"

  echo "=== Settings & Backup Paths ==="
  echo "  SETTINGS_FILE:    $settings_file"
  echo "  DFM_CONFIG_DIR:   $DFM_CONFIG_DIR"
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

  local broken_links
  broken_links="$(find "$HOME" "$HOME/.config" -maxdepth 3 -type l ! -exec test -e {} \; -print 2>/dev/null | sort -u || true)"
  if [ -n "$broken_links" ]; then
    echo ""
    echo "=== Broken Symlinks (Warning) ==="
    printf '%s\n' "$broken_links" | sed 's/^/  /'
  fi
}

describe_action() {
  local action="${1:-}"
  case "$action" in
    tree)
      cat <<EOF
dfm tree — Interactive Dotfiles & Folders Manager

Opens a fast curses TUI to manage which files and folders in ~/
and ~/.config/ are backed up to:
  $BACKUP_DIR

Controls:
  j/k, C-d/C-u  Move / scroll
  l/→, h/←, BS  Unfold inline + jump to child / fold or parent
  Enter         Zoom into a folder
  Space         Toggle backup ([ON] / [*ON] / [Off] / [*Off])
  x             Queue delete ([*Del], confirmed on w)
  s             Toggle file sizes
  i / /         Filter paths (Enter to keep, c to clear)
  p / ?         Toggle preview pane
  w / q         Save changes / Quit without saving
EOF
      ;;
    dump)
      cat <<EOF
dfm dump [mgr|all] — Export Installed Package Lists

Exports lists of currently installed packages (without upgrading)
for all enabled managers:
  $ENABLED_MANAGERS

Saved lists in $APPS_DIR:
EOF
      ls -lh "$APPS_DIR" 2>/dev/null || echo "  (none yet)"
      ;;
    update)
      cat <<EOF
dfm update [mgr|all] — Upgrade Packages & Refresh Lists

Upgrades installed packages non-interactively and then refreshes
their saved lists in:
  $APPS_DIR

Enabled managers:
  $ENABLED_MANAGERS
EOF
      ;;
    restore)
      cat <<EOF
dfm restore [all|dotfiles|repos|mgr] — Restore Environment

Restores your backed-up environment onto this machine:
  1. Brewfile (if brew is enabled)
  2. Dotfiles symlinks ($BACKUP_DIR -> ~)
  3. Standalone GitHub repos ($GITHUB_MANIFEST)
  4. Remaining package/plugin managers ($ENABLED_MANAGERS)
  5. Optional personal script ($USER_SETUP_SCRIPT)
EOF
      ;;
    repos)
      cat <<EOF
dfm repos — Sync Standalone GitHub Config Repos

Clones missing repos or runs 'git pull --ff-only' for existing
repos listed in:
  $GITHUB_MANIFEST

Entries:
EOF
      [ -f "$GITHUB_MANIFEST" ] && cat "$GITHUB_MANIFEST" || echo "  (not found)"
      ;;
    snapshot)
      cat <<EOF
dfm snapshot — Backup Unpushed GitHub Configs

Mirrors each repo in $GITHUB_MANIFEST (excluding .git) into:
  $SNAPSHOTS_DIR

Protects uncommitted/unpushed local edits in your sync folder
without cluttering your GitHub commit history.
EOF
      ;;
    schedule)
      cat <<EOF
dfm schedule [weekly [day] [HH:MM]|daily [HH:MM]|off|status|run]

Configures automatic scheduled updates (runs 'dfm update all'
and 'dfm snapshot'):
  macOS: launchd (~/Library/LaunchAgents/com.dfm.scheduled-update.plist)
  Linux: crontab (# dfm-scheduled-update)

Examples:
  dfm schedule weekly mon 09:30
  dfm schedule daily 21:00

Current status:
EOF
      manage_schedule status
      ;;
    init)
      cat <<EOF
dfm init — Initialize User Config

Creates default configuration files in $DFM_CONFIG_DIR if they
do not already exist (never overwrites existing files):
  - $DFM_CONFIG_DIR/settings.conf
  - $DFM_CONFIG_DIR/github_repos.txt
EOF
      ;;
    setup)
      cat <<EOF
dfm setup — First-Time Machine Bootstrap

Sets up a brand-new macOS or Linux machine from scratch:
  1. Installs Homebrew (macOS) & core tools (stow, fzf, jq)
  2. Initializes ~/.config/dfm/ (dfm init)
  3. Links dfm into ~/.local/bin/dfm (if not installed via Brew)
  4. Runs 'dfm restore all'
EOF
      ;;
    status)
      cat <<EOF
dfm status — Active Configuration & Manager Status

Displays all resolved paths from $DFM_CONFIG_DIR/settings.conf
and checks availability + saved package counts for each manager.
EOF
      ;;
  esac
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

  if [ -z "$sub" ]; then
    if command -v fzf >/dev/null 2>&1; then
      sub="$(printf '%s\n' \
        "weekly  - Schedule weekly (default: Sunday 10:00)" \
        "daily   - Schedule daily (default: 10:00)" \
        "off     - Disable scheduled updates" \
        "status  - Show current schedule" \
        "run     - Run scheduled update now" \
        | fzf --height=30% --reverse --bind='ctrl-j:down,ctrl-k:up,esc:abort' --prompt="dfm schedule> " \
        | awk '{print $1}')" || return 0
      [ -z "$sub" ] && return 0
    else
      sub="status"
    fi
  fi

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

run_menu_action() {
  local choice="${1:-}"
  case "$choice" in
    tree)     bash "$ROOT_DIR/core/manage_backup.sh" ;;
    dump)     run_managers dump all ;;
    update)   run_managers update all ;;
    restore)  restore_target all ;;
    repos)    bash "$ROOT_DIR/core/install_repos.sh" ;;
    snapshot) snapshot_github_repos ;;
    schedule) manage_schedule "" ;;
    init)     init_config ;;
    setup)    bash "$ROOT_DIR/core/install.sh" ;;
    status)   show_status; printf "\nPress Enter to continue..."; read -r _ ;;
  esac
}

interactive_menu() {
  require_cmd_hint fzf || exit 1
  local ver cfg_path bkp_path
  ver="$(get_version)"
  cfg_path="${DFM_CONFIG_DIR/#$HOME/~}/settings.conf"
  bkp_path="${BACKUP_DIR/#$HOME/~}"

  printf '%s\n' \
    "tree      - Manage dotfiles & folders tree (Sync folder)" \
    "dump      - Dump all enabled app/package lists to $APPS_DIR" \
    "update    - Upgrade all enabled apps & dump lists" \
    "restore   - Restore dotfiles symlinks, GitHub repos & saved apps" \
    "repos     - Clone / pull standalone GitHub config repos" \
    "snapshot  - Snapshot GitHub config repos to $SNAPSHOTS_DIR" \
    "schedule  - Configure automatic updates (launchd on macOS / cron on Linux)" \
    "init      - Create default config files in $DFM_CONFIG_DIR" \
    "setup     - First-time machine bootstrap (Homebrew, deps, links & restore)" \
    "status    - Show current settings & manager status" \
    | fzf --height=70% --reverse \
        --preview="bash \"$ROOT_DIR/dfm\" _describe {1}" \
        --preview-window="right:58%:wrap:hidden" \
        --bind="ctrl-j:down,ctrl-k:up,?:toggle-preview,ctrl-/:toggle-preview,esc:abort,enter:execute(bash \"$ROOT_DIR/dfm\" _run {1})" \
        --header="dfm v${ver}
Config: ${cfg_path}
Backup: ${bkp_path}
Type to filter | ↑/↓ C-j/C-k: move | ?: description | Enter: run | Esc: quit" \
        --prompt="dfm> " >/dev/null || true
}

usage() {
  cat <<EOF
Usage: dfm [command] [args]

Commands:
  (no args)                      Open interactive menu
  init                           Initialize ~/.config/dfm/settings.conf & github_repos.txt
  setup                          First-time machine bootstrap (brew, deps, links & restore)
  tree                           Open dotfiles & folders tree manager
  dump [mgr|all]                 Dump installed package lists (default: all)
  update [mgr|all]               Upgrade packages and dump lists (default: all)
  restore [all|dotfiles|repos|mgr]
                                 Restore dotfiles symlinks, GitHub repos & packages (default: all)
  repos                          Clone/update standalone GitHub config repos
  snapshot                       Snapshot GitHub config repos to SNAPSHOTS_DIR
  schedule [status|weekly [day] [HH:MM]|daily [HH:MM]|off|run]
                                 Manage automatic scheduled updates
  status                         Show settings and package manager status
  -v, --version                  Show dfm version
EOF
}

main() {
  local cmd="${1:-}"
  case "$cmd" in
    _describe) describe_action "${2:-}"; return 0 ;;
    -v|--version|version) show_version; return 0 ;;
    -h|--help|help) usage; return 0 ;;
  esac

  ensure_brew_in_path

  case "$cmd" in
    "")       interactive_menu ;;
    _run)     run_menu_action "${2:-}" ;;
    init)     init_config ;;
    setup)    bash "$ROOT_DIR/core/install.sh" ;;
    tree)     bash "$ROOT_DIR/core/manage_backup.sh" "${2:-}" ;;
    dump)     run_managers dump "${2:-all}" ;;
    update)   run_managers update "${2:-all}" ;;
    restore)  restore_target "${2:-all}" ;;
    repos)    bash "$ROOT_DIR/core/install_repos.sh" ;;
    snapshot) snapshot_github_repos ;;
    schedule) shift; manage_schedule "$@" ;;
    status)   show_status ;;
    *)        echo "Unknown command: $cmd" >&2; usage; exit 1 ;;
  esac
}

main "$@"
