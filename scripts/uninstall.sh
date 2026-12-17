#!/usr/bin/env bash
# Remove what install.sh put in place. Files that differ from the repo version
# (local edits) are kept unless FORCE=1. Backups (*.bak-*) are never touched.
source "$(dirname "$0")/lib.sh"
has_component watcher && user_systemctl stop software-factory-watch.service
while read -r src dest; do
  [ -e "$dest" ] || continue
  if render "$src" | cmp -s - "$dest" || [ -n "${FORCE:-}" ]; then
    rm -f "$dest"; echo "removed   ${dest/#$HOME/\~}"
  else
    echo "kept (locally modified, use FORCE=1) ${dest/#$HOME/\~}"
  fi
done < <(entries)
if has_component button && [ -f "$TASKS_MAIN" ] && grep -q "const FACTORY_AGENT" "$TASKS_MAIN"; then
  button remove "$TASKS_MAIN" "$STAMP"
fi
has_component watcher && user_systemctl daemon-reload
exit 0
