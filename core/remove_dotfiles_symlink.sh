#!/bin/bash
set -euo pipefail

BASEDIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "$BASEDIR/lib/common.sh"
load_dfm_settings "$BASEDIR"

if command -v python3 >/dev/null 2>&1 && [ -f "$BASEDIR/core/symlinks.py" ]; then
  python3 "$BASEDIR/core/symlinks.py" unlink
else
  pushd "$BACKUP_DIR" >/dev/null
  stow -D -t ~ .
  popd >/dev/null
fi
