#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/common.sh"
load_dfm_settings "$SCRIPT_DIR"

main() {
  local backup_path="${1:-}"

  if is_macos; then
    sudo -v || true
    if ! command -v brew >/dev/null 2>&1; then
      echo "Installing Homebrew..."
      /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    fi
    ensure_brew_in_path

    for dep in stow jq; do
      command -v "$dep" >/dev/null 2>&1 || brew install "$dep"
    done
  else
    for dep in stow python3; do
      require_cmd_hint "$dep" || exit 1
    done
  fi

  # Configure or initialize backup path in ~/.config/dfm/settings.conf
  if [ -n "$backup_path" ]; then
    bash "$SCRIPT_DIR/dfm" config "$backup_path"
  else
    bash "$SCRIPT_DIR/dfm" init
  fi

  # Link dfm CLI into ~/.local/bin/dfm when not already installed via Homebrew
  if ! command -v dfm >/dev/null 2>&1; then
    mkdir -p "$HOME/.local/bin"
    ln -sfn "$SCRIPT_DIR/dfm" "$HOME/.local/bin/dfm"
    echo "Linked $HOME/.local/bin/dfm -> $SCRIPT_DIR/dfm"
  fi

  # Restore dotfiles, GitHub repos, and package lists
  bash "$SCRIPT_DIR/dfm" restore all
}

main "$@"
