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

# Paths may be given with a leading ~ (config.local, setup answers).
expand_home() { case "$1" in "~") echo "$HOME" ;; "~/"*) echo "$HOME/${1#\~/}" ;; *) echo "$1" ;; esac; }
# How a path is written inside installed markdown: ~/... when under $HOME, so
# the docs never contain a user name.
tilde_path() { case "$1" in "$HOME") echo "~" ;; "$HOME/"*) echo "~/${1#"$HOME"/}" ;; *) echo "$1" ;; esac; }
TEAM_DIR="$(expand_home "${TEAM_DIR%/}")"
OPENCODE="$(expand_home "$OPENCODE")"
WORKTREE_BASE="$(expand_home "${WORKTREE_BASE%/}")"
TEAM_DIR_SHOWN="$(tilde_path "$TEAM_DIR")"

# Every @NAME@ placeholder that render() fills in (@TEAM_DIR@ and @HOME@ are
# handled separately below).
VARS="OPENCODE CLAUDE_MODEL CLAUDE_NAME
  LEAD_FALLBACK LEAD_FALLBACK_NAME REVIEW_FALLBACK REVIEW_FALLBACK_NAME
  ARCHITECT_FALLBACK ARCHITECT_FALLBACK_NAME SECURITY_FALLBACK SECURITY_FALLBACK_NAME
  BUILD_MODEL BUILD_NAME RELEASE_MODEL RELEASE_NAME QA_MODEL QA_NAME
  PRODUCT_MODEL PRODUCT_NAME DESIGN_MODEL DESIGN_NAME
  WATCH_AUTO WATCH_INTERVAL WATCH_IDLE_EXIT WATCH_MAX_HANDOVERS WATCH_NOTIFY
  WORKTREE_BASE INTEGRATION_BRANCH"
# The button script reads these from the environment.
export CLAUDE_MODEL CLAUDE_NAME LEAD_FALLBACK

has_component() { [[ " $COMPONENTS " == *" $1 "* ]]; }

# entries: prints "src dest" pairs (dest absolute) for the selected components
entries() {
  grep -v -e '^\s*#' -e '^\s*$' "$MANIFEST" | while read -r comp src dest; do
    has_component "$comp" || continue
    case "$dest" in
      @TEAM_DIR@/*) dest="$TEAM_DIR/${dest#@TEAM_DIR@/}" ;;
      *) dest="$HOME/$dest" ;;
    esac
    printf '%s %s\n' "$src" "$dest"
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
  val="${TEAM_DIR_SHOWN//|/\\|}"; val="${val//&/\\&}"
  sed "${args[@]}" -e "s|@TEAM_DIR@|$val|g" -e "s|@HOME@|$HOME|g" "$REPO/$1"
}

button() { python3 -I "$REPO/herdr-tasks/factory-button.py" "$@"; }

# systemctl --user, unless disabled (tests set FACTORY_NO_SYSTEMD=1)
user_systemctl() {
  [ -n "${FACTORY_NO_SYSTEMD:-}" ] && return 0
  command -v systemctl >/dev/null || return 0
  systemctl --user "$@" >/dev/null 2>&1 || true
}
