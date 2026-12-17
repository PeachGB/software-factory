#!/usr/bin/env bash
# Install the repo into $HOME. Identical files are skipped; any file that
# differs is backed up as <file>.bak-<timestamp> before being replaced.
# DRY=1 shows what would change without writing anything.
source "$(dirname "$0")/lib.sh"
dry="${DRY:-}"
changed=0
watcher_changed=0
while read -r src dest; do
  if [ -e "$dest" ] && render "$src" | cmp -s - "$dest"; then
    continue
  fi
  changed=1
  if [ -n "$dry" ]; then
    echo "would install ${dest/#$HOME/\~}$([ -e "$dest" ] && echo " (backup existing)")"
    continue
  fi
  mkdir -p "$(dirname "$dest")"
  if [ -e "$dest" ]; then
    cp -p "$dest" "$dest.bak-$STAMP"
    echo "backup    ${dest/#$HOME/\~}.bak-$STAMP"
  fi
  render "$src" > "$dest.tmp-$STAMP"
  [ -x "$REPO/$src" ] && chmod +x "$dest.tmp-$STAMP"
  mv "$dest.tmp-$STAMP" "$dest"
  echo "installed ${dest/#$HOME/\~}"
  case "$src" in watch/*|systemd/*) watcher_changed=1 ;; esac
done < <(entries)

if ! has_component button || button check "$TASKS_MAIN"; then
  :
elif [ -n "$dry" ]; then
  echo "would add the Factory button to ${TASKS_MAIN/#$HOME/\~}"; changed=1
else
  button apply "$TASKS_MAIN" "$STAMP"
  changed=1
  if command -v herdr-app >/dev/null; then
    herdr-app check "$(dirname "$TASKS_MAIN")"
  fi
fi
if [ "$watcher_changed" = 1 ] && [ -z "$dry" ]; then
  user_systemctl daemon-reload
  # a running watcher picks up the new version
  user_systemctl try-restart software-factory-watch.service
fi
[ "$changed" = 0 ] && echo "Everything already up to date."
exit 0
