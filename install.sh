#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/common.sh"
load_dfm_settings "$SCRIPT_DIR"

main() {
  if is_macos; then
    sudo -v || true
    if ! command -v brew >/dev/null 2>&1; then
      echo "Installing Homebrew..."
      /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    fi
    ensure_brew_in_path

    # Ensure core dependencies exist before stowing
    for dep in stow fzf jq; do
      command -v "$dep" >/dev/null 2>&1 || brew install "$dep"
    done
  else
    for dep in stow fzf python3; do
      require_cmd_hint "$dep" || exit 1
    done
  fi

  # Install Brewfile first on macOS/Linuxbrew so runtimes (node, python, etc.) exist
  if command -v brew >/dev/null 2>&1 && [[ " $ENABLED_MANAGERS " == *" brew "* ]]; then
    bash "$SCRIPT_DIR/managers/brew.sh" install || echo "Warning: brew install encountered errors; continuing." >&2
  fi

  # Symlink dotfiles from BACKUP_DIR -> ~
  bash "$SCRIPT_DIR/install_dotfiles.sh"

  # Link dfm CLI into ~/.local/bin/dfm for zsh/bash/fish
  mkdir -p "$HOME/.local/bin"
  ln -sfn "$SCRIPT_DIR/dfm.sh" "$HOME/.local/bin/dfm"
  echo "Linked $HOME/.local/bin/dfm -> $SCRIPT_DIR/dfm.sh"

  # Clone standalone GitHub config repos
  bash "$SCRIPT_DIR/install_repos.sh"

  # Run remaining enabled package/plugin managers
  for mgr in $ENABLED_MANAGERS; do
    [ "$mgr" = "brew" ] && continue
    local mgr_script="$SCRIPT_DIR/managers/${mgr}.sh"
    [ -f "$mgr_script" ] || continue
    echo ">>> Installing via $mgr..."
    bash "$mgr_script" install || echo "Warning: [$mgr] install failed; continuing." >&2
  done

  # Run optional personal setup hook (gitignored)
  if [ -f "$SCRIPT_DIR/user_scripts/setup.sh" ]; then
    echo ">>> Running user_scripts/setup.sh..."
    bash "$SCRIPT_DIR/user_scripts/setup.sh"
  fi
}

main "$@"
