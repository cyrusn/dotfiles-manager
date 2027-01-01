#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/common.sh"
load_dfm_settings "$SCRIPT_DIR"
ensure_brew_in_path
export PATH="$HOME/.local/bin:$PATH"

mkdir -p "$LOGS_DIR"
LOG_FILE="$LOGS_DIR/update_$(date +%Y-%m-%d).log"

{
  echo "=== Scheduled update started: $(date) ==="

  bash "$SCRIPT_DIR/dfm" update all || echo "Warning: some managers reported errors during update."
  bash "$SCRIPT_DIR/dfm" snapshot || echo "Warning: snapshot step reported errors."

  echo "=== Scheduled update finished: $(date) ==="
} 2>&1 | tee -a "$LOG_FILE"
