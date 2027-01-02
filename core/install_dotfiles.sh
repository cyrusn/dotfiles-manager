#!/bin/bash
set -euo pipefail

BASEDIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "$BASEDIR/lib/common.sh"
load_dfm_settings "$BASEDIR"

mkdir -p "$HOME/.config" "$HOME/.ssh" "$BACKUP_DIR"
chmod 700 "$HOME/.ssh"

if command -v python3 >/dev/null 2>&1 && [ -f "$BASEDIR/core/symlinks.py" ]; then
  python3 "$BASEDIR/core/symlinks.py" restore
else
  pushd "$BACKUP_DIR" >/dev/null
  stow --ignore='\.DS_Store' -v -t ~ .
  popd >/dev/null
fi

chmod 600 "$HOME/.ssh"/id_* 2>/dev/null || true
chmod 644 "$HOME/.ssh"/*.pub 2>/dev/null || true
