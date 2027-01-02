#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/common.sh"
load_dfm_settings "$SCRIPT_DIR"

if command -v python3 >/dev/null 2>&1 && [ -f "$SCRIPT_DIR/core/repos.py" ]; then
  exec python3 "$SCRIPT_DIR/core/repos.py" sync
fi

if [ ! -f "$GITHUB_MANIFEST" ]; then
  echo "Warning: GITHUB_MANIFEST not found ($GITHUB_MANIFEST); skipping repos." >&2
  exit 0
fi

while IFS= read -r line || [ -n "$line" ]; do
  [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]] && continue

  read -r rel_path repo_url <<< "$line"
  target="$HOME/$rel_path"

  if [ -d "$target/.git" ]; then
    echo "Updating $rel_path..."
    git -C "$target" pull --ff-only || echo "Warning: skipped pull for $rel_path (dirty or diverged)"
  elif [ -e "$target" ]; then
    echo "Warning: $target exists and is not a git repo; skipping."
  else
    echo "Cloning $repo_url -> $target"
    mkdir -p "$(dirname "$target")"
    git clone "$repo_url" "$target"
  fi
done < "$GITHUB_MANIFEST"
