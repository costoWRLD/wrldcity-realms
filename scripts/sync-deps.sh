#!/usr/bin/env bash
# Copies the standard Gno packages this project imports (and everything they
# import) from the local gno checkout into ./deps, so `gno test` finds them in
# the workspace instead of downloading them. Downloading is broken on native
# Windows (backslashes end up in the package path).
#
# deps/ is git-ignored and never deployed: on the testnet these packages
# already exist at the same paths.
#
# Usage (Git Bash):  bash scripts/sync-deps.sh [path-to-gno-repo]
set -euo pipefail

GNO_REPO="${1:-/c/dev/gno-setup/gno}"
EXAMPLES="$GNO_REPO/examples"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$ROOT/deps"

# Direct imports of our own packages, plus test helpers.
queue=$(grep -rhoE '"gno\.land/p/[^"]+"' "$ROOT/p" "$ROOT/r" --include='*.gno' | tr -d '"' | sort -u)
queue="$queue gno.land/p/nt/uassert/v0 gno.land/p/nt/urequire/v0 gno.land/p/nt/testutils/v0"

rm -rf "$DEST"
mkdir -p "$DEST"
declare -A seen
while [ -n "$(echo $queue)" ]; do
  set -- $queue
  pkg="$1"; shift; queue="$*"
  [ -n "${seen[$pkg]:-}" ] && continue
  seen[$pkg]=1
  # Our own packages live in the workspace already.
  case "$pkg" in gno.land/p/dev/*|gno.land/r/dev/*) continue;; esac
  src="$EXAMPLES/$pkg"
  if [ ! -f "$src/gnomod.toml" ]; then
    echo "missing in gno repo: $pkg" >&2; exit 1
  fi
  mkdir -p "$DEST/$pkg"
  # Package sources and gnomod only (no tests or filetests).
  find "$src" -maxdepth 1 -type f \( -name '*.gno' ! -name '*_test.gno' ! -name '*_filetest.gno' -o -name 'gnomod.toml' \) -exec cp {} "$DEST/$pkg/" \;
  more=$(grep -hoE '"gno\.land/p/[^"]+"' "$DEST/$pkg"/*.gno 2>/dev/null | tr -d '"' | sort -u || true)
  queue="$queue $more"
done
echo "synced ${#seen[@]} packages into deps/ from $(git -C "$GNO_REPO" rev-parse --short HEAD)"
