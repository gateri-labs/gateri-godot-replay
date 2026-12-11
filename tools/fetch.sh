#!/usr/bin/env bash
# Download and verify the engine or GdUnit4 into .cache/ and print the path.
#   tools/fetch.sh godot [stable|next]    prints the engine binary
#   tools/fetch.sh gdunit                 prints the GdUnit4 addon folder
# The sha256 pins live beside this file; a download that does not match is deleted and the command fails.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CACHE="$ROOT/.cache"
mkdir -p "$CACHE"
fetch() { # url sha256 file
  local file="$CACHE/$3"
  if [[ -f "$file" ]] && [[ "$(sha256sum "$file" | cut -d' ' -f1)" == "$2" ]]; then return 0; fi
  rm -f "$file"
  curl --fail --silent --show-error --location --retry 3 --output "$file" "$1" >&2
  [[ "$(sha256sum "$file" | cut -d' ' -f1)" == "$2" ]] || { rm -f "$file"; printf 'fetch: sha256 mismatch for %s\n' "$1" >&2; exit 1; }
}
case "${1:-}" in
  godot)
    channel="${2:-stable}"
    IFS=$'\t' read -r _ version url sha binary < <(grep -P "^${channel}\t" "$ROOT/tools/godot-versions.tsv")
    dest="$CACHE/godot-$version"
    if [[ ! -x "$dest/$binary" ]]; then
      fetch "$url" "$sha" "godot-$version.zip"
      mkdir -p "$dest"
      unzip -qo "$CACHE/godot-$version.zip" -d "$dest"
      chmod +x "$dest/$binary"
    fi
    printf '%s\n' "$dest/$binary"
    ;;
  gdunit)
    IFS=$'\t' read -r version url sha folder < <(grep -vP '^(#|$)' "$ROOT/tools/gdunit-version.tsv")
    dest="$CACHE/gdunit-$version"
    if [[ ! -d "$dest/gdUnit4" ]]; then
      fetch "$url" "$sha" "gdunit-$version.zip"
      mkdir -p "$dest"
      unzip -qo "$CACHE/gdunit-$version.zip" -d "$dest/extract"
      mv "$dest/extract/$folder" "$dest/gdUnit4"
      rm -r "$dest/extract"
    fi
    printf '%s\n' "$dest/gdUnit4"
    ;;
  *) printf 'usage: fetch.sh godot [stable|next] | gdunit\n' >&2; exit 2 ;;
esac
