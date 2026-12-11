# Sourced by the scripts in this folder after they have set GODOT. Refuses an engine that is not Godot 4.7.x: an older or newer one
# fails in confusing ways (class names that do not resolve, an addon that does not parse) and says nothing about the version.
# Every script imports into a fresh scratch project, so an import cache from another version or a half-finished import is never reused.
godot_require_47() {
  local seen
  seen="$("$1" --version 2> /dev/null | head -n 1)" || seen=""
  if [[ "$seen" != 4.7.* ]]; then
    printf 'This needs Godot 4.7.x (tested with 4.7.2), but %s is: %s\nUnset GODOT to use the pinned engine (tools/fetch.sh godot stable), or point GODOT at a 4.7 binary.\n' "$1" "${seen:-not an engine}" >&2
    exit 2
  fi
}
