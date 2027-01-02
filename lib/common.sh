#!/bin/bash
# Shared helpers and settings loader for dotfiles-manager (dfm)

load_dfm_settings() {
  local root_dir="$1"
  SCRIPT_DIR="$root_dir"
  DFM_CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/dfm"
  local default_data_dir="${XDG_DATA_HOME:-$HOME/.local/share}/dfm-data"

  # Clear derived variables before sourcing so reloads always reflect settings.conf
  unset BACKUP_ROOT DFM_DATA_DIR BACKUP_DIR APPS_DIR SNAPSHOTS_DIR LOGS_DIR GITHUB_MANIFEST USER_SETUP_SCRIPT ENABLED_MANAGERS

  if [ -f "$DFM_CONFIG_DIR/settings.conf" ]; then
    # shellcheck disable=SC1091
    source "$DFM_CONFIG_DIR/settings.conf"
  elif [ -f "$SCRIPT_DIR/config/settings.conf" ]; then
    # Fallback for legacy local-folder setups
    # shellcheck disable=SC1091
    source "$SCRIPT_DIR/config/settings.conf"
  fi

  # Single root setting (supports legacy DFM_DATA_DIR if present)
  BACKUP_ROOT="${BACKUP_ROOT:-${DFM_DATA_DIR:-$default_data_dir}}"
  [ "$BACKUP_ROOT" != "/" ] && BACKUP_ROOT="${BACKUP_ROOT%/}"
  DFM_DATA_DIR="$BACKUP_ROOT"

  # Derived paths under BACKUP_ROOT (still overridable if set in legacy settings.conf)
  BACKUP_DIR="${BACKUP_DIR:-$BACKUP_ROOT/dotfiles}"
  APPS_DIR="${APPS_DIR:-$BACKUP_ROOT/apps}"
  SNAPSHOTS_DIR="${SNAPSHOTS_DIR:-$BACKUP_ROOT/repo_snapshots}"
  LOGS_DIR="${LOGS_DIR:-$BACKUP_ROOT/logs}"

  # Prefer synced files inside BACKUP_ROOT; fall back to ~/.config/dfm for backwards compatibility
  if [ -z "${GITHUB_MANIFEST:-}" ]; then
    if [ -f "$BACKUP_ROOT/github_repos.txt" ] || [ ! -f "$DFM_CONFIG_DIR/github_repos.txt" ]; then
      GITHUB_MANIFEST="$BACKUP_ROOT/github_repos.txt"
    else
      GITHUB_MANIFEST="$DFM_CONFIG_DIR/github_repos.txt"
    fi
  fi

  if [ -z "${USER_SETUP_SCRIPT:-}" ]; then
    if [ -f "$BACKUP_ROOT/setup.sh" ] || [ ! -f "$DFM_CONFIG_DIR/setup.sh" ]; then
      USER_SETUP_SCRIPT="$BACKUP_ROOT/setup.sh"
    else
      USER_SETUP_SCRIPT="$DFM_CONFIG_DIR/setup.sh"
    fi
  fi

  ENABLED_MANAGERS="${ENABLED_MANAGERS:-brew npm pip uv cargo vscode tpm yazi}"

  export SCRIPT_DIR DFM_CONFIG_DIR DFM_DATA_DIR BACKUP_ROOT BACKUP_DIR APPS_DIR SNAPSHOTS_DIR LOGS_DIR GITHUB_MANIFEST USER_SETUP_SCRIPT ENABLED_MANAGERS
}

is_macos() {
  [ "$(uname -s)" = "Darwin" ]
}

ensure_brew_in_path() {
  if [ -x /opt/homebrew/bin/brew ]; then
    eval "$(/opt/homebrew/bin/brew shellenv bash)"
  elif [ -x /usr/local/bin/brew ]; then
    eval "$(/usr/local/bin/brew shellenv bash)"
  elif [ -x /home/linuxbrew/.linuxbrew/bin/brew ]; then
    eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv bash)"
  fi
}

require_cmd_hint() {
  local cmd="$1"
  if command -v "$cmd" >/dev/null 2>&1; then
    return 0
  fi
  echo "Error: '$cmd' is required but not installed." >&2
  if is_macos; then
    echo "  Install on macOS: brew install $cmd" >&2
  elif command -v apt-get >/dev/null 2>&1; then
    echo "  Install on Debian/Ubuntu: sudo apt-get install -y $cmd" >&2
  elif command -v dnf >/dev/null 2>&1; then
    echo "  Install on Fedora: sudo dnf install -y $cmd" >&2
  elif command -v pacman >/dev/null 2>&1; then
    echo "  Install on Arch: sudo pacman -S $cmd" >&2
  fi
  return 1
}
