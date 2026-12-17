# Shared helpers. Sourced by the other scripts.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MANIFEST="$REPO/scripts/manifest"
TASKS_MAIN="${TASKS_MAIN:-$HOME/.config/herdr-app/mods/tasks/main.js}"
STAMP="$(date +%Y%m%d-%H%M%S)"

# Settings: defaults, then the user's config.local (written by setup.sh).
CONFIG_LOCAL="${CONFIG_LOCAL:-$REPO/config.local}"
# shellcheck source=/dev/null
source "$REPO/config.defaults"
# shellcheck source=/dev/null
[ -f "$CONFIG_LOCAL" ] && source "$CONFIG_LOCAL"

# Every @NAME@ placeholder that render() fills in.
VARS="OPENCODE CLAUDE_MODEL CLAUDE_NAME
  LEAD_FALLBACK LEAD_FALLBACK_NAME REVIEW_FALLBACK REVIEW_FALLBACK_NAME
  ARCHITECT_FALLBACK ARCHITECT_FALLBACK_NAME SECURITY_FALLBACK SECURITY_FALLBACK_NAME
  BUILD_MODEL BUILD_NAME RELEASE_MODEL RELEASE_NAME QA_MODEL QA_NAME
  PRODUCT_MODEL PRODUCT_NAME DESIGN_MODEL DESIGN_NAME"
# The button script reads these from the environment.
export CLAUDE_MODEL CLAUDE_NAME LEAD_FALLBACK

has_component() { [[ " $COMPONENTS " == *" $1 "* ]]; }

# entries: prints "src dest" pairs (dest absolute) for the selected components
entries() {
  grep -v -e '^\s*#' -e '^\s*$' "$MANIFEST" | while read -r comp src dest; do
    has_component "$comp" && printf '%s %s\n' "$src" "$HOME/$dest"
  done
}

# render <repo-file>: prints the file with every @NAME@ filled in
render() {
  local args=() v val
  for v in $VARS; do
    val="${!v}"
    val="${val//\\/\\\\}"; val="${val//|/\\|}"; val="${val//&/\\&}"
    args+=(-e "s|@$v@|$val|g")
  done
  sed "${args[@]}" -e "s|@HOME@|$HOME|g" "$REPO/$1"
}

button() { python3 -I "$REPO/herdr-tasks/factory-button.py" "$@"; }
