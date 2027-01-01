#!/bin/bash
set -euo pipefail

BASEDIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "$BASEDIR/lib/common.sh"
load_dfm_settings "$BASEDIR"

mkdir -p "$HOME/.config" "$HOME/.ssh" "$BACKUP_DIR"
chmod 700 "$HOME/.ssh"

pushd "$BACKUP_DIR" >/dev/null
stow -t ~ .
popd >/dev/null

chmod 600 "$HOME/.ssh"/id_* 2>/dev/null || true
chmod 644 "$HOME/.ssh"/*.pub 2>/dev/null || true
