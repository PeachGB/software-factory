#!/usr/bin/env bash
# Self-tests that never touch installed files: shell syntax, and the Factory
# button script run apply/check/remove on a temporary copy of the tasks mod.
source "$(dirname "$0")/lib.sh"
fail=0
for f in "$REPO"/scripts/*.sh "$REPO"/setup.sh "$REPO"/bin/factory-agent; do
  bash -n "$f" || { echo "syntax error: $f"; fail=1; }
done
python3 -I -m py_compile "$REPO/herdr-tasks/factory-button.py" || fail=1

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
  btn remove "$tmp/main.js" t3 && cmp -s "$tmp/main.js" "$tmp/clean.js" || { echo "FAIL: remove does not restore"; fail=1; }
else
  echo "skip button test: $TASKS_MAIN not found"
fi
[ "$fail" = 0 ] && echo "all tests passed"
exit $fail
