#!/bin/bash
# Shared helpers and settings loader for dotfiles-manager (dfm)

load_dfm_settings() {
  local root_dir="$1"
  SCRIPT_DIR="$root_dir"
  DFM_CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/dfm"
  DFM_DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/dfm-data"

  # Defaults (safe when installed via Homebrew or ~/.local/share/dfm)
  BACKUP_DIR="$DFM_DATA_DIR/dotfiles"
  APPS_DIR="$DFM_DATA_DIR/apps"
  SNAPSHOTS_DIR="$DFM_DATA_DIR/repo_snapshots"
  LOGS_DIR="$DFM_DATA_DIR/logs"
  GITHUB_MANIFEST="$DFM_CONFIG_DIR/github_repos.txt"
  USER_SETUP_SCRIPT="$DFM_CONFIG_DIR/setup.sh"
  ENABLED_MANAGERS="brew npm pip uv cargo vscode tpm yazi"

  if [ -f "$DFM_CONFIG_DIR/settings.conf" ]; then
    # shellcheck disable=SC1091
    source "$DFM_CONFIG_DIR/settings.conf"
  elif [ -f "$SCRIPT_DIR/config/settings.conf" ]; then
    # Fallback for legacy local-folder setups
    # shellcheck disable=SC1091
    source "$SCRIPT_DIR/config/settings.conf"
  fi

  export SCRIPT_DIR DFM_CONFIG_DIR DFM_DATA_DIR BACKUP_DIR APPS_DIR SNAPSHOTS_DIR LOGS_DIR GITHUB_MANIFEST USER_SETUP_SCRIPT ENABLED_MANAGERS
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
