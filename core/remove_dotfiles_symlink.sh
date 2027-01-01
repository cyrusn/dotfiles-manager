#!/bin/bash
set -euo pipefail

BASEDIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "$BASEDIR/lib/common.sh"
load_dfm_settings "$BASEDIR"

pushd "$BACKUP_DIR" >/dev/null
stow -D -t ~ .
popd >/dev/null
