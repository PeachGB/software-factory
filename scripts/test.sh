#!/usr/bin/env bash
# Self-tests that never touch installed files: shell syntax, and the Factory
# button script run apply/check/remove on a temporary copy of the tasks mod.
source "$(dirname "$0")/lib.sh"
fail=0
for f in "$REPO"/scripts/*.sh "$REPO"/setup.sh "$REPO"/bin/factory-agent; do
  bash -n "$f" || { echo "syntax error: $f"; fail=1; }
done
python3 -I -m py_compile "$REPO/herdr-tasks/factory-button.py" || fail=1
python3 -I -c 'import ast,sys; ast.parse(open(sys.argv[1]).read())' "$REPO/watch/factory-watch" || fail=1

# --- factory-watch: detection and every handover case, with fake hc/queue -------
python3 -I -W error::ResourceWarning "$REPO/tests/test_watch.py" -q 2>&1 | tail -n 3 | grep -q '^OK' \
  || { echo "FAIL: watcher tests (run: python3 tests/test_watch.py)"; fail=1; }

if [ -f "$TASKS_MAIN" ]; then
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  cp "$TASKS_MAIN" "$tmp/main.js"
  btn() { python3 -I "$REPO/herdr-tasks/factory-button.py" "$@" >/dev/null; }
  # start from a copy without the button, apply, check, remove, compare
  btn remove "$tmp/main.js" t0
  cp "$tmp/main.js" "$tmp/clean.js"
  btn check "$tmp/main.js" && { echo "FAIL: check passes on clean copy"; fail=1; }
  btn apply "$tmp/main.js" t1 && btn check "$tmp/main.js" || { echo "FAIL: apply/check"; fail=1; }
  btn apply "$tmp/main.js" t2 || fail=1
  [ "$(grep -c 'const FACTORY_AGENT' "$tmp/main.js")" = 1 ] || { echo "FAIL: apply not idempotent"; fail=1; }
  # re-apply with other settings: replaces the button instead of duplicating it
  CLAUDE_MODEL=sonnet CLAUDE_NAME=Sonnet btn apply "$tmp/main.js" t4 || fail=1
  [ "$(grep -c 'const FACTORY_AGENT' "$tmp/main.js")" = 1 ] && grep -q '"sonnet"' "$tmp/main.js" \
    || { echo "FAIL: settings change not applied cleanly"; fail=1; }
  btn check "$tmp/main.js" && { echo "FAIL: check ignores settings"; fail=1; }
  # a duplicated button (left by an old installer) is detected and repaired
  btn apply "$tmp/main.js" t5
  python3 -I - "$tmp/main.js" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read()
i = s.index("\nconst FACTORY_AGENT = {"); j = s.index("\n};", i) + 3
open(p, "w").write(s[:j] + s[i:j] + s[j:])
PY
  btn check "$tmp/main.js" && { echo "FAIL: duplicate not detected"; fail=1; }
  btn apply "$tmp/main.js" t6 && btn check "$tmp/main.js" \
    && [ "$(grep -c 'const FACTORY_AGENT' "$tmp/main.js")" = 1 ] || { echo "FAIL: duplicate not repaired"; fail=1; }
  btn remove "$tmp/main.js" t3 && cmp -s "$tmp/main.js" "$tmp/clean.js" || { echo "FAIL: remove does not restore"; fail=1; }
else
  echo "skip button test: $TASKS_MAIN not found"
fi
# --- No personal paths in the repo -------------------------------------------
# Tracked and new (not ignored) files must not contain this machine's home,
# user name or any /home/<user>/ or /Users/<user>/ path.
files="$(git -C "$REPO" ls-files --cached --others --exclude-standard 2>/dev/null || (cd "$REPO" && find . -type f ! -path './.git/*'))"
user="$(id -un)"
leaks="$(cd "$REPO" && printf '%s\n' "$files" | grep -v '^scripts/test.sh$' | while read -r f; do
  [ -f "$f" ] || continue
  grep -nH -e "$HOME" -e '/home/[A-Za-z0-9._-]\+' -e '/Users/[A-Za-z0-9._-]\+' "$f" 2>/dev/null
  grep -nHw -e "$user" "$f" 2>/dev/null
done || true)"
if [ -n "$leaks" ]; then echo "FAIL: personal paths/user names in the repo:"; echo "$leaks"; fail=1; fi

# --- Install into a fake home with a custom team folder ------------------------
fh="$(mktemp -d)"
cfg="$fh/config.local"
printf 'TEAM_DIR="~/work/team rules"\nCOMPONENTS="team templates launcher skill agents commands watcher"\n' > "$cfg"
if HOME="$fh" FACTORY_NO_SYSTEMD=1 CONFIG_LOCAL="$cfg" "$REPO/scripts/install.sh" >/dev/null; then
  [ -x "$fh/.local/bin/factory-watch" ] && [ -f "$fh/.config/systemd/user/software-factory-watch.service" ] \
    || { echo "FAIL: watcher not installed"; fail=1; }
  grep -q '^AUTO = setting("AUTO", "1", True)' "$fh/.local/bin/factory-watch" || { echo "FAIL: watcher settings not filled in"; fail=1; }
  [ -f "$fh/work/team rules/TEAM.md" ] || { echo "FAIL: team files not in TEAM_DIR"; fail=1; }
  [ -e "$fh/software-factory" ] && { echo "FAIL: default team folder created"; fail=1; }
  grep -q 'Read ~/work/team rules/TEAM.md' "$fh/.config/herdr-core/templates/factory-build.md" \
    || { echo "FAIL: template does not point at TEAM_DIR"; fail=1; }
  if grep -rn -e '@[A-Z_]*@' "$fh" --exclude=config.local >/dev/null; then
    echo "FAIL: unfilled placeholders:"; grep -rn -e '@[A-Z_]*@' "$fh" --exclude=config.local | head; fail=1
  fi
  if grep -rln -e "$fh/work" "$fh" --include='*.md' >/dev/null; then
    echo "FAIL: absolute team path in markdown (should be ~/...)"; fail=1
  fi
  HOME="$fh" CONFIG_LOCAL="$cfg" "$REPO/scripts/check.sh" >/dev/null || { echo "FAIL: check after install"; fail=1; }
  # pull round trip: an edit to an installed file comes back with placeholders intact
  work="$(mktemp -d)"
  cp -a "$REPO/." "$work/"
  echo "Extra line from a local edit." >> "$fh/.config/herdr-core/templates/factory-build.md"
  sed -i 's|Read ~/work/team rules/TEAM.md|Always read ~/work/team rules/TEAM.md|' "$fh/.config/herdr-core/templates/factory-qa.md"
  HOME="$fh" CONFIG_LOCAL="$cfg" "$work/scripts/pull.sh" >/dev/null
  tail -1 "$work/templates/factory-build.md" | grep -q 'Extra line from a local edit.' || { echo "FAIL: pull lost an edit"; fail=1; }
  grep -q '^command: @OPENCODE@ mini -m @BUILD_MODEL@$' "$work/templates/factory-build.md" || { echo "FAIL: pull baked in placeholders"; fail=1; }
  grep -q 'Always read @TEAM_DIR@/TEAM.md' "$work/templates/factory-qa.md" || { echo "FAIL: pull did not restore @TEAM_DIR@"; fail=1; }
  rm -rf "$work"
else
  echo "FAIL: install into fake home"; fail=1
fi
rm -rf "$fh"

[ "$fail" = 0 ] && echo "all tests passed"
exit $fail
