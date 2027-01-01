#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/common.sh"
load_dfm_settings "$SCRIPT_DIR"

main() {
  # Link ~/.terminal_settings -> this directory
  local target_link="$HOME/.terminal_settings"
  if [ -L "$target_link" ]; then
    ln -sfn "$SCRIPT_DIR" "$target_link"
  elif [ ! -e "$target_link" ]; then
    ln -s "$SCRIPT_DIR" "$target_link"
  fi

  if is_macos; then
    sudo -v || true
    if ! command -v brew >/dev/null 2>&1; then
      echo "Installing Homebrew..."
      /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    fi
    ensure_brew_in_path

    for dep in stow fzf jq; do
      command -v "$dep" >/dev/null 2>&1 || brew install "$dep"
    done
  else
    for dep in stow fzf python3; do
      require_cmd_hint "$dep" || exit 1
    done
  fi

  # Link dfm CLI into ~/.local/bin/dfm for zsh/bash/fish
  mkdir -p "$HOME/.local/bin"
  ln -sfn "$SCRIPT_DIR/dfm" "$HOME/.local/bin/dfm"
  echo "Linked $HOME/.local/bin/dfm -> $SCRIPT_DIR/dfm"

  # Restore dotfiles, GitHub repos, and package lists
  bash "$SCRIPT_DIR/dfm" restore all
}

main "$@"
