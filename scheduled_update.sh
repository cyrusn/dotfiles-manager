#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/common.sh"
load_dfm_settings "$SCRIPT_DIR"
ensure_brew_in_path
export PATH="$HOME/.local/bin:$PATH"

mkdir -p "$SCRIPT_DIR/logs"
LOG_FILE="$SCRIPT_DIR/logs/update_$(date +%Y-%m-%d).log"

{
  echo "=== Scheduled update started: $(date) ==="

  bash "$SCRIPT_DIR/dfm.sh" update all || echo "Warning: some managers reported errors during update."
  bash "$SCRIPT_DIR/dfm.sh" snapshot || echo "Warning: snapshot step reported errors."

  cd "$SCRIPT_DIR"
  if [ -n "$(git status --porcelain)" ]; then
    git add -A
    git commit -m "chore: scheduled update $(date +%Y-%m-%d)"
    echo "Committed updated scripts."
  else
    echo "No tracked changes to commit."
  fi

  echo "=== Scheduled update finished: $(date) ==="
} 2>&1 | tee -a "$LOG_FILE"
