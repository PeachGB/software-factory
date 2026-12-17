# Shared helpers. Sourced by the other scripts.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MANIFEST="$REPO/scripts/manifest"
TASKS_MAIN="${TASKS_MAIN:-$HOME/.config/herdr-app/mods/tasks/main.js}"
STAMP="$(date +%Y%m%d-%H%M%S)"

# entries: prints "src dest" pairs (dest absolute)
entries() {
  grep -v -e '^\s*#' -e '^\s*$' "$MANIFEST" | while read -r src dest; do
    printf '%s %s\n' "$src" "$HOME/$dest"
  done
}

# render <repo-file>: prints the file with @HOME@ replaced by $HOME
render() { sed "s|@HOME@|$HOME|g" "$REPO/$1"; }
