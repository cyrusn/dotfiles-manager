#!/bin/bash
# Shared helpers and settings loader for dotfiles-manager

load_dfm_settings() {
  local root_dir="$1"
  SCRIPT_DIR="$root_dir"

  # Defaults
  BACKUP_DIR="$SCRIPT_DIR/dotfiles"
  APPS_DIR="$SCRIPT_DIR/apps"
  SNAPSHOTS_DIR="$SCRIPT_DIR/repo_snapshots"
  GITHUB_MANIFEST="$SCRIPT_DIR/config/github_repos.txt"
  ENABLED_MANAGERS="brew npm pip uv cargo vscode fisher tpm yazi"

  if [ -f "$SCRIPT_DIR/config/settings.conf" ]; then
    # shellcheck disable=SC1091
    source "$SCRIPT_DIR/config/settings.conf"
  fi

  export SCRIPT_DIR BACKUP_DIR APPS_DIR SNAPSHOTS_DIR GITHUB_MANIFEST ENABLED_MANAGERS
}

is_macos() {
  [ "$(uname -s)" = "Darwin" ]
}

ensure_brew_in_path() {
  if [ -x /opt/homebrew/bin/brew ]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  elif [ -x /usr/local/bin/brew ]; then
    eval "$(/usr/local/bin/brew shellenv)"
  elif [ -x /home/linuxbrew/.linuxbrew/bin/brew ]; then
    eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"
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
