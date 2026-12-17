#!/usr/bin/env bash
# Compare the repo (rendered for this $HOME) with what is installed. Read-only.
# Exit 0 when everything matches. VERBOSE=1 prints full diffs.
source "$(dirname "$0")/lib.sh"
status=0
while read -r src dest; do
  if [ ! -e "$dest" ]; then
    echo "missing   ${dest/#$HOME/\~}"; status=1
  elif ! render "$src" | cmp -s - "$dest"; then
    echo "differs   ${dest/#$HOME/\~}"; status=1
    [ -n "${VERBOSE:-}" ] && { render "$src" | diff -u --label "repo:$src" --label "$dest" - "$dest" || true; }
  else
    echo "ok        ${dest/#$HOME/\~}"
  fi
done < <(entries)
if ! has_component button; then
  :
elif button check "$TASKS_MAIN"; then
  echo "ok        tasks mod Factory button"
else
  echo "differs   tasks mod Factory button (missing or other settings)"; status=1
fi
exit $status
