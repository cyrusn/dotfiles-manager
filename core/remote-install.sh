#!/bin/bash
# One-line installer for Linux & macOS (without Homebrew)
set -euo pipefail

REPO_URL="${DFM_REPO_URL:-https://github.com/cyrusn/dotfiles-manager.git}"
INSTALL_DIR="${DFM_INSTALL_DIR:-$HOME/.local/share/dfm}"
BIN_DIR="${DFM_BIN_DIR:-$HOME/.local/bin}"

if ! command -v git >/dev/null 2>&1; then
  echo "Error: git is required." >&2
  exit 1
fi

if [ -d "$INSTALL_DIR/.git" ]; then
  echo "Updating dfm in $INSTALL_DIR..."
  git -C "$INSTALL_DIR" pull --ff-only
else
  echo "Installing dfm to $INSTALL_DIR..."
  mkdir -p "$(dirname "$INSTALL_DIR")"
  git clone "$REPO_URL" "$INSTALL_DIR"
fi

mkdir -p "$BIN_DIR"
ln -sfn "$INSTALL_DIR/dfm" "$BIN_DIR/dfm"
chmod +x "$INSTALL_DIR/dfm" "$INSTALL_DIR"/core/*.sh "$INSTALL_DIR"/core/*.py "$INSTALL_DIR"/managers/*.sh

"$BIN_DIR/dfm" init

echo ""
echo "dfm installed to $BIN_DIR/dfm"
echo "Make sure $BIN_DIR is in your PATH, then run: dfm setup"
