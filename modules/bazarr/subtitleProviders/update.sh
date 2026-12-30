#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
OUT_FILE="$SCRIPT_DIR/gen/providers.nix"

echo "=== Updating Bazarr subtitle providers ==="

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

# The Bazarr of the nixpkgs that this flake pins
BAZARR=$(nix build --no-link --print-out-paths --inputs-from "$REPO_ROOT" nixpkgs#bazarr)
echo "  Bazarr: $BAZARR"

# The providers and their settings. Bazarr's own wrapper runs dump-providers.py
# instead of bazarr.py, so it gets Bazarr's Python and PYTHONPATH.
sed "s|$BAZARR/lib/bazarr/bazarr.py|$SCRIPT_DIR/dump-providers.py $BAZARR/lib/bazarr|" \
  "$BAZARR/bin/bazarr" >"$WORKDIR/dump-providers"
chmod +x "$WORKDIR/dump-providers"
HOME="$WORKDIR" "$WORKDIR/dump-providers" >"$WORKDIR/providers.json" 2>"$WORKDIR/dump.log" || {
  cat "$WORKDIR/dump.log" >&2
  exit 1
}

mkdir -p "$SCRIPT_DIR/gen"
nix eval --raw --impure --expr "
  let
    lib = (builtins.getFlake \"$REPO_ROOT\").inputs.nixpkgs.lib;
    generate = import $SCRIPT_DIR/generate.nix { inherit lib; };
  in
  generate.mkProvidersFile (builtins.fromJSON (builtins.readFile \"$WORKDIR/providers.json\"))
" >"$OUT_FILE.tmp"
mv "$OUT_FILE.tmp" "$OUT_FILE"
(cd "$REPO_ROOT" && nix fmt -- "$OUT_FILE" >/dev/null)

echo "  Wrote $OUT_FILE ($(grep -c '^  [a-zA-Z0-9]* = {$' "$OUT_FILE") providers)"
echo "Done."
