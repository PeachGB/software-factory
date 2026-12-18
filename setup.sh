#!/usr/bin/env bash
# Interactive setup: checks requirements, asks what to install and which models
# to use, saves the answers to config.local, shows the plan, then installs.
# On an existing installation it updates in place: install locations are kept
# (not asked again) and your previous answers are the defaults.
#   ./setup.sh               ask (Enter accepts the [default])
#   ./setup.sh --yes         accept every default without asking
#   ./setup.sh --reconfigure also ask for install locations on an existing install
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_LOCAL="${CONFIG_LOCAL:-$REPO/config.local}"
MODELPICK="python3 -I $REPO/scripts/modelpick.py"
YES=""
RECONFIGURE=""
UPDATE=""
DRY=""
for arg in "$@"; do
  case "$arg" in
    -y|--yes) YES=1 ;;
    --reconfigure) RECONFIGURE=1 ;;
    --dry-run) DRY=1 ;;
    update) UPDATE=1; YES=1 ;;
    -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
    *) echo "unknown option: $arg (see --help)" >&2; exit 2 ;;
  esac
done

bold() { printf '\033[1m%s\033[0m\n' "$*"; }
ok()   { printf '  \033[32m✓\033[0m %s\n' "$*"; }
warn() { printf '  \033[33m!\033[0m %s\n' "$*"; }
bad()  { printf '  \033[31m✗\033[0m %s\n' "$*"; }

# ask <var> <question> <default>
ask() {
  local reply=""
  if [ -z "$YES" ]; then
    read -r -p "  $2 [$3]: " reply || true
  fi
  printf -v "$1" '%s' "${reply:-$3}"
}
# yesno <question> <default y|n>  -> exit status
yesno() {
  local reply=""
  if [ -z "$YES" ]; then
    read -r -p "  $1 [$([ "$2" = y ] && echo Y/n || echo y/N)]: " reply || true
  fi
  reply="${reply:-$2}"
  [[ "$reply" =~ ^[YySs] ]]
}

# Current settings: defaults, then a previous config.local if there is one.
# shellcheck source=/dev/null
source "$REPO/config.defaults"
ALL_COMPONENTS="$COMPONENTS"
KNOWN_COMPONENTS=""
if [ -f "$CONFIG_LOCAL" ]; then
  # shellcheck source=/dev/null
  source "$CONFIG_LOCAL"
fi

expand_home() { case "$1" in "~") echo "$HOME" ;; "~/"*) echo "$HOME/${1#\~/}" ;; *) echo "$1" ;; esac; }
tilde_path() { case "$1" in "$HOME") echo "~" ;; "$HOME/"*) echo "~/${1#"$HOME"/}" ;; *) echo "$1" ;; esac; }
TEAM_DIR="$(expand_home "${TEAM_DIR%/}")"

# Existing installation? Then keep its locations. Without a config.local (an
# install made before setup.sh existed), read the team folder from an installed
# template ("Read <folder>/TEAM.md ...").
INSTALLED=""
installed_template="$HOME/.config/herdr-core/templates/factory-lead.md"
if [ -f "$CONFIG_LOCAL" ]; then
  INSTALLED="config.local"
elif [ -f "$installed_template" ]; then
  INSTALLED="installed files"
  found="$(sed -n 's/^Read \(.*\)\/TEAM\.md for the operating contract.*/\1/p' "$installed_template" | head -n 1)"
  [ -n "$found" ] && TEAM_DIR="$(expand_home "$found")"
elif [ -f "$TEAM_DIR/TEAM.md" ]; then
  INSTALLED="installed files"
fi
OLD_TEAM_DIR="$TEAM_DIR"
OPENCODE="$(expand_home "$OPENCODE")"

bold "Software factory setup"
echo "  Installs the factory-* agent team for Herdr, Claude Code and OpenCode."
echo "  Nothing is written until you confirm at the end."
if [ -n "$UPDATE" ] && [ ! -f "$CONFIG_LOCAL" ]; then
  echo "No existing installation found in this config (no config.local). Run ./setup.sh first." >&2
  exit 1
fi
echo

# --- 1. Requirements ---------------------------------------------------------
bold "1. Checking requirements"
missing=0
for c in hc claude python3; do
  if command -v "$c" >/dev/null; then ok "$c ($(command -v "$c"))"; else bad "$c not found"; missing=1; fi
done
[ -x "$OPENCODE" ] || OPENCODE="$(command -v opencode || echo "$OPENCODE")"
if [ -x "$OPENCODE" ]; then ok "opencode ($OPENCODE)"; else bad "opencode not found"; missing=1; fi

GO_MODELS=""
if [ -x "$OPENCODE" ]; then
  GO_MODELS="$("$OPENCODE" models 2>/dev/null | grep '^opencode-go/' || true)"
  if [ -n "$GO_MODELS" ]; then ok "OpenCode Go connected ($(wc -l <<<"$GO_MODELS") models)"
  else warn "OpenCode Go models not found: run opencode, then /connect and sign in to OpenCode"; fi
fi
TASKS_MAIN="${TASKS_MAIN:-$HOME/.config/herdr-app/mods/tasks/main.js}"
if [ -f "$TASKS_MAIN" ]; then ok "Herdr tasks mod found"; HAS_TASKS=1
else warn "Herdr tasks mod not found: the task queue button will be skipped"; HAS_TASKS=""; fi
if [ "$missing" = 1 ]; then
  echo
  warn "Some requirements are missing. The files can still be installed, but the agents won't run until they're installed."
  if [ -n "$UPDATE" ]; then
    warn "Some requirements are missing; updating the files anyway."
  else
    yesno "Continue anyway?" n || exit 1
  fi
fi
echo

# --- 2. Components -----------------------------------------------------------
# --- update mode: apply with the saved settings, no questions ------------------
if [ -n "$UPDATE" ]; then
  bold "Software factory update"
  echo "  Applying the repo with your saved settings (./setup.sh to change them)."
  for c in $ALL_COMPONENTS; do
    [[ " $COMPONENTS " == *" $c "* ]] || warn "new component available: $c (run ./setup.sh to add it)"
  done
  if [ -n "$DRY" ]; then
    CONFIG_LOCAL="$CONFIG_LOCAL" TASKS_MAIN="$TASKS_MAIN" DRY=1 "$REPO/scripts/install.sh" | sed 's/^/  /'
  else
    CONFIG_LOCAL="$CONFIG_LOCAL" TASKS_MAIN="$TASKS_MAIN" "$REPO/scripts/install.sh" | sed 's/^/  /'
    echo
    if CONFIG_LOCAL="$CONFIG_LOCAL" TASKS_MAIN="$TASKS_MAIN" "$REPO/scripts/check.sh" >/dev/null; then
      ok "Installed files match the repo and your settings."
    else
      bad "Some files don't match; run: make diff"; exit 1
    fi
  fi
  exit 0
fi

bold "2. What to install"
declare -A DESC=(
  [team]="team rules (TEAM.md + role docs)  -> $(tilde_path "$TEAM_DIR")/"
  [templates]="hc role templates (factory-*)     -> ~/.config/herdr-core/templates/"
  [launcher]="Claude -> OpenCode Go fallback    -> ~/.local/bin/factory-agent"
  [skill]="'factory' skill (Claude + OpenCode) -> ~/.claude/skills/factory/"
  [agents]="factory-lead agent (Claude + OpenCode)"
  [commands]="/factory and /fallback slash commands (Claude + OpenCode)"
  [button]="Factory button in the Herdr task queue"
  [watcher]="watcher: moves roles to OpenCode Go when Claude hits its limit mid-task"
  [workflow]="task worktrees + dev integration (factory-worktree / factory-commit / factory-status)"
)
chosen=""
# A previous config.local from before KNOWN_COMPONENTS existed knew these:
[ -f "$CONFIG_LOCAL" ] && [ -z "$KNOWN_COMPONENTS" ] && KNOWN_COMPONENTS="team templates launcher skill agents commands button"
for c in team templates launcher skill agents commands button watcher workflow; do
  def=n; [[ " $COMPONENTS " == *" $c "* ]] && def=y
  # a component added since the last setup: offer it (yes by default)
  if [ -n "$KNOWN_COMPONENTS" ] && [[ " $KNOWN_COMPONENTS " != *" $c "* ]] && [[ " $ALL_COMPONENTS " == *" $c "* ]]; then
    def=y; [ -n "$YES" ] || echo "  (new)"
  fi
  if [ "$c" = button ] && [ -z "$HAS_TASKS" ]; then continue; fi
  if yesno "${DESC[$c]}?" "$def"; then chosen+="$c "; fi
done
COMPONENTS="${chosen% }"
[ -n "$YES" ] && echo "  $COMPONENTS"
if [ -n "$INSTALLED" ] && [ -z "$RECONFIGURE" ]; then
  echo "  Team rules folder: $(tilde_path "$TEAM_DIR") (kept)"
else while :; do
  ask answer "Folder for the team rules (templates and agents point here)" "$(tilde_path "$TEAM_DIR")"
  answer="$(expand_home "${answer%/}")"
  case "$answer" in
    /*) TEAM_DIR="$answer"; break ;;
    *) warn "Use an absolute path or one starting with ~/"; [ -n "$YES" ] && exit 1 ;;
  esac
done; fi
if [[ " $COMPONENTS " == *" watcher "* ]]; then
  if yesno "When Claude hits its limit mid-task, move the role to OpenCode Go automatically? (no = only notify; use /fallback)" "$([ "$WATCH_AUTO" = 0 ] && echo n || echo y)"; then
    WATCH_AUTO=1
  else
    WATCH_AUTO=0
  fi
fi
if [[ " $COMPONENTS " == *" workflow "* ]]; then
  old_branch="$INTEGRATION_BRANCH"
  ask INTEGRATION_BRANCH "Branch that finished tasks integrate into (factory-commit merges into it)" "$INTEGRATION_BRANCH"
  # a plain charset check (the value is written into sourced config and the
  # scripts, so no shell metacharacters) plus git's own branch-name rules
  if [ -z "$INTEGRATION_BRANCH" ] || [[ "$INTEGRATION_BRANCH" == -* ]] \
     || [[ "$INTEGRATION_BRANCH" == *[!A-Za-z0-9._/-]* ]] \
     || ! git check-ref-format --branch "$INTEGRATION_BRANCH" >/dev/null 2>&1; then
    warn "invalid branch name; keeping $old_branch"
    INTEGRATION_BRANCH="$old_branch"
  fi
fi
if [[ " $COMPONENTS " == *" templates "* && " $COMPONENTS " != *" launcher "* ]]; then
  warn "The Claude role templates start through factory-agent; adding the launcher too."
  COMPONENTS+=" launcher"
fi
echo

# --- 3. Models ---------------------------------------------------------------
bold "3. Models"
printf '  %-10s %-34s %s\n' "Role" "Model" "Fallback if Claude is unavailable"
printf '  %-10s %-34s %s\n' lead "claude/$CLAUDE_MODEL" "$LEAD_FALLBACK" \
  architect "claude/$CLAUDE_MODEL" "$ARCHITECT_FALLBACK" review "claude/$CLAUDE_MODEL" "$REVIEW_FALLBACK" \
  security "claude/$CLAUDE_MODEL" "$SECURITY_FALLBACK" build "$BUILD_MODEL" - release "$RELEASE_MODEL" - \
  qa "$QA_MODEL" - product "$PRODUCT_MODEL" - design "$DESIGN_MODEL" -

# pick_model <VAR>: numbered suggestions with one-line pros/cons (models.json);
# Enter keeps the current one, a number picks it, "n" types another id.
pick_model() {
  local var=$1 old="${!1}" reply picked="" id name name_var="${1/_MODEL/_NAME}"
  [ "$name_var" = "$var" ] && name_var="${var}_NAME"
  echo
  $MODELPICK show "$var" "$old" || true
  [ -z "$YES" ] && { read -r -p "  choice: " reply || true; } || true
  case "$reply" in
    "") return 0 ;;
    n|N)
      read -r -p "  model id: " picked || true
      [ -z "$picked" ] && return 0
      ;;
    *)
      picked="$($MODELPICK get "$var" "$reply" 2>/dev/null)" || picked=""
      if [ -z "$picked" ]; then
        warn "invalid choice; keeping ${old}"
        return 0
      fi
      ;;
  esac
  id="${picked%%$'\t'*}"; name="${picked#*$'\t'}"
  if [ -n "$GO_MODELS" ] && [[ "$id" == opencode-go/* ]] && ! grep -qx "$id" <<<"$GO_MODELS"; then
    warn "$id is not in your OpenCode Go model list (opencode models). Keeping it anyway."
  fi
  printf -v "$var" '%s' "$id"
  printf -v "$name_var" '%s' "${name:-${id#opencode-go/}}"
}
if ! yesno "Use these models?" y; then
  echo "  Cost column: allowance used per typical agent session ($ = under 0.3% of your"
  echo "  monthly OpenCode Go allowance, $$ = under 1%, $$$ ~ 2%, $$$$ ~ 3%, $$$$$ over 4%)."
  echo "  Option 1 is the recommendation."
  old_claude="$CLAUDE_MODEL"
  pick_model CLAUDE_MODEL
  if [ "$CLAUDE_MODEL" != "$old_claude" ]; then
    CLAUDE_NAME="$(tr '[:lower:]' '[:upper:]' <<<"${CLAUDE_MODEL:0:1}")${CLAUDE_MODEL:1}"
  fi
  pick_model LEAD_FALLBACK
  pick_model ARCHITECT_FALLBACK
  pick_model REVIEW_FALLBACK
  pick_model SECURITY_FALLBACK
  pick_model BUILD_MODEL
  pick_model RELEASE_MODEL
  pick_model QA_MODEL
  pick_model PRODUCT_MODEL
  pick_model DESIGN_MODEL
fi
echo

# --- 4. Save + plan ----------------------------------------------------------
new_config="$(cat <<EOF
# Written by setup.sh on $(date '+%Y-%m-%d %H:%M'). Re-run ./setup.sh to change it.
COMPONENTS="$COMPONENTS"
KNOWN_COMPONENTS="$ALL_COMPONENTS"
TEAM_DIR="$(tilde_path "$TEAM_DIR")"
OPENCODE="$(tilde_path "$OPENCODE")"
CLAUDE_MODEL="$CLAUDE_MODEL"; CLAUDE_NAME="$CLAUDE_NAME"
LEAD_FALLBACK="$LEAD_FALLBACK"; LEAD_FALLBACK_NAME="$LEAD_FALLBACK_NAME"
REVIEW_FALLBACK="$REVIEW_FALLBACK"; REVIEW_FALLBACK_NAME="$REVIEW_FALLBACK_NAME"
ARCHITECT_FALLBACK="$ARCHITECT_FALLBACK"; ARCHITECT_FALLBACK_NAME="$ARCHITECT_FALLBACK_NAME"
SECURITY_FALLBACK="$SECURITY_FALLBACK"; SECURITY_FALLBACK_NAME="$SECURITY_FALLBACK_NAME"
BUILD_MODEL="$BUILD_MODEL"; BUILD_NAME="$BUILD_NAME"
RELEASE_MODEL="$RELEASE_MODEL"; RELEASE_NAME="$RELEASE_NAME"
QA_MODEL="$QA_MODEL"; QA_NAME="$QA_NAME"
PRODUCT_MODEL="$PRODUCT_MODEL"; PRODUCT_NAME="$PRODUCT_NAME"
DESIGN_MODEL="$DESIGN_MODEL"; DESIGN_NAME="$DESIGN_NAME"
WATCH_AUTO=$WATCH_AUTO; WATCH_INTERVAL=$WATCH_INTERVAL; WATCH_IDLE_EXIT=$WATCH_IDLE_EXIT
WATCH_MAX_HANDOVERS=$WATCH_MAX_HANDOVERS; WATCH_NOTIFY=$WATCH_NOTIFY
WORKTREE_BASE="$(tilde_path "$WORKTREE_BASE")"
INTEGRATION_BRANCH="$INTEGRATION_BRANCH"
EOF
)"
tmp_config="$(mktemp)"
trap 'rm -f "$tmp_config"' EXIT
printf '%s\n' "$new_config" > "$tmp_config"

bold "4. Plan"
plan="$(CONFIG_LOCAL="$tmp_config" TASKS_MAIN="$TASKS_MAIN" DRY=1 "$REPO/scripts/install.sh")"
if grep -q "Everything already up to date" <<<"$plan"; then
  ok "Everything is already installed with these settings."
else
  sed 's/^/  /' <<<"$plan"
  echo "  (Any file that gets replaced is backed up first as <file>.bak-<timestamp>.)"
fi
echo
if ! yesno "Save these settings to config.local and install?" y; then
  echo "  Nothing was changed."; exit 0
fi

# --- 5. Install --------------------------------------------------------------
if [ -f "$CONFIG_LOCAL" ]; then
  cp -p "$CONFIG_LOCAL" "$CONFIG_LOCAL.bak-$(date +%Y%m%d-%H%M%S)"
  cp -p "$CONFIG_LOCAL" "$CONFIG_LOCAL.previous"
fi
cp "$tmp_config" "$CONFIG_LOCAL"
ok "saved ${CONFIG_LOCAL/#$HOME/\~}"
CONFIG_LOCAL="$CONFIG_LOCAL" TASKS_MAIN="$TASKS_MAIN" "$REPO/scripts/install.sh" | sed 's/^/  /'

# The team folder moved: offer to remove the copies left in the old one.
if [ "$OLD_TEAM_DIR" != "$TEAM_DIR" ] && [ -d "$OLD_TEAM_DIR" ]; then
  old_config="$(mktemp)"
  { [ -f "$CONFIG_LOCAL.previous" ] && cat "$CONFIG_LOCAL.previous"; echo "TEAM_DIR=\"$OLD_TEAM_DIR\""; echo 'COMPONENTS="team"'; } > "$old_config"
  stale="$(CONFIG_LOCAL="$old_config" "$REPO/scripts/check.sh" 2>/dev/null | sed -n 's/^ok  *//p' | grep -v 'Factory button' || true)"
  rm -f "$old_config"
  if [ -n "$stale" ]; then
    echo
    warn "The team folder moved. These unmodified files are still in the old folder $(tilde_path "$OLD_TEAM_DIR"):"
    sed 's/^/      /' <<<"$stale"
    if yesno "Remove them?" n; then
      while read -r f; do rm -f "$(expand_home "$f")"; done <<<"$stale"
      rmdir "$OLD_TEAM_DIR" 2>/dev/null && ok "removed $(tilde_path "$OLD_TEAM_DIR")" || ok "removed the files (folder kept: it has other files)"
    fi
  fi
fi
rm -f "$CONFIG_LOCAL.previous"
echo
bold "5. Verifying"
if CONFIG_LOCAL="$CONFIG_LOCAL" TASKS_MAIN="$TASKS_MAIN" "$REPO/scripts/check.sh" >/dev/null; then
  ok "Installed files match the repo and your settings."
else
  bad "Some files don't match; run: make diff"; exit 1
fi
echo
bold "Done. How to use it"
echo "  - In Claude Code or OpenCode (inside Herdr): /factory <goal>"
echo "  - From a shell: hc run --bg --cwd <repo> factory-lead \"<goal>\""
[[ " $COMPONENTS " == *" button "* ]] && echo "  - Herdr task queue: open Tasks, pick a project, click Factory once, then Start"
if [[ " $COMPONENTS " == *" watcher "* ]]; then
  echo "  - If Claude hits its limit mid-task, the watcher moves the role to OpenCode Go$([ "$WATCH_AUTO" = 0 ] && echo " (notify-only: you confirm with /fallback)")"
  echo "  - Manually: /fallback in OpenCode or Claude Code, or factory-watch fallback <terminal>"
  echo "  - Watcher state: factory-watch status  |  log: factory-watch log"
else
  echo "  - Force the fallback: factory-agent --mark-down $CLAUDE_MODEL (undo: --mark-up)"
fi
if [[ " $COMPONENTS " == *" workflow "* ]]; then
  echo "  - Task workflow: factory-worktree new <slug> → work → factory-commit -m '...' → factory-worktree done <slug>"
fi
