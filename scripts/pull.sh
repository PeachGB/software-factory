#!/usr/bin/env bash
# Bring edits made to installed files back into the repo.
# Only the lines you changed are carried over, so @NAME@
# placeholders on untouched lines stay intact. In the changed lines, your
# paths are turned back into @TEAM_DIR@ / @HOME@ so no user path reaches the repo.
# Only reads installed files; writes only inside the repo. Review with git diff.
source "$(dirname "$0")/lib.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# unpersonalize <file>: replace this machine's paths with placeholders
unpersonalize() {
  local f=$1 esc
  for v in "$TEAM_DIR" "$TEAM_DIR_SHOWN"; do
    esc="$(printf '%s' "$v" | sed 's/[][\.*^$|]/\\&/g')"
    sed -i "s|$esc|@TEAM_DIR@|g" "$f"
  done
  esc="$(printf '%s' "$HOME" | sed 's/[][\.*^$|]/\\&/g')"
  sed -i "s|$esc|@HOME@|g" "$f"
}

while read -r src dest; do
  if [ ! -e "$dest" ]; then
    echo "skip (not installed) ${dest/#$HOME/\~}"; continue
  fi
  render "$src" > "$tmp/rendered"
  cmp -s "$tmp/rendered" "$dest" && continue
  cp "$dest" "$tmp/installed"
  unpersonalize "$tmp/installed"
  render "$src" > "$tmp/rendered"
  unpersonalize "$tmp/rendered"
  # rendered and repo files have the same lines (placeholders never add
  # lines), so apply the rendered->installed line changes to the repo file.
  python3 -I - "$REPO/$src" "$tmp/rendered" "$tmp/installed" <<'PY'
import difflib, sys
repo_path, rendered_path, installed_path = sys.argv[1:4]
repo = open(repo_path, encoding="utf-8").read().splitlines(keepends=True)
rendered = open(rendered_path, encoding="utf-8").read().splitlines(keepends=True)
installed = open(installed_path, encoding="utf-8").read().splitlines(keepends=True)
if len(repo) != len(rendered):
    sys.exit("line count mismatch")
out = []
for op, i1, i2, j1, j2 in difflib.SequenceMatcher(None, rendered, installed, autojunk=False).get_opcodes():
    out += repo[i1:i2] if op == "equal" else installed[j1:j2]
open(repo_path, "w", encoding="utf-8").write("".join(out))
PY
  echo "pulled    $src"
done < <(entries)
echo "Done. Review with: git -C \"$REPO\" diff"
