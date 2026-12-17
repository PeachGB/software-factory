#!/usr/bin/env bash
# Copy the installed files back into the repo (for edits made in place).
# Only reads installed files; writes only inside the repo. Review with git diff.
source "$(dirname "$0")/lib.sh"
while read -r src dest; do
  if [ ! -e "$dest" ]; then
    echo "skip (not installed) ${dest/#$HOME/\~}"; continue
  fi
  if render "$src" 2>/dev/null | cmp -s - "$dest"; then continue; fi
  mkdir -p "$(dirname "$REPO/$src")"
  sed "s|$HOME|@HOME@|g" "$dest" > "$REPO/$src"
  [ -x "$dest" ] && chmod +x "$REPO/$src"
  echo "pulled    $src"
done < <(entries)
echo "Done. Review with: git -C \"$REPO\" diff"
