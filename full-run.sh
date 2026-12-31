#!/bin/bash
set -euo pipefail

# Resolve the real path of this repo (e.g., inside your cloud sync folder)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET_LINK="$HOME/.terminal_settings"

# Step 2: Link ~/.terminal_settings -> this directory
if [ -L "$TARGET_LINK" ]; then
  ln -sfn "$SCRIPT_DIR" "$TARGET_LINK"
elif [ -e "$TARGET_LINK" ]; then
  echo "Error: $TARGET_LINK already exists and is not a symlink. Please move or remove it first." >&2
  exit 1
else
  ln -s "$SCRIPT_DIR" "$TARGET_LINK"
fi

echo "Linked $TARGET_LINK -> $SCRIPT_DIR"

# Step 3: Run full installation
bash "$TARGET_LINK/install.sh"
