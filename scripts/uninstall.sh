#!/usr/bin/env bash
# Remove what install.sh put in place. Files that differ from the repo version
# (local edits) are kept unless FORCE=1. Backups (*.bak-*) are never touched.
source "$(dirname "$0")/lib.sh"
while read -r src dest; do
  [ -e "$dest" ] || continue
  if render "$src" | cmp -s - "$dest" || [ -n "${FORCE:-}" ]; then
    rm -f "$dest"; echo "removed   ${dest/#$HOME/\~}"
  else
    echo "kept (locally modified, use FORCE=1) ${dest/#$HOME/\~}"
  fi
done < <(entries)
if python3 -I "$REPO/herdr-tasks/factory-button.py" check "$TASKS_MAIN"; then
  python3 -I "$REPO/herdr-tasks/factory-button.py" remove "$TASKS_MAIN" "$STAMP"
fi
