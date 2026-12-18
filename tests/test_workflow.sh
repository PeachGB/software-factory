#!/usr/bin/env bash
# Workflow tests: factory-worktree / factory-commit / factory-status on a
# temporary git repo, with a temporary WORKTREE_BASE and a fake hc. Never
# touches the real ~/dev/worktrees, real repos, real terminals or the queue.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Hermetic: never inherit factory or git environment from the caller (a hook,
# an agent shell) — everything happens inside the mktemp dir below.
unset FACTORY_WORKTREE_BASE FACTORY_INTEGRATION_BRANCH
unset $(git rev-parse --local-env-vars 2>/dev/null) 2>/dev/null || true
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

fail=0
ok_t() { printf 'ok   %s\n' "$*"; }
bad_t() { printf 'FAIL %s\n' "$*"; fail=1; }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
WT="$tmp/worktrees"

# The scripts in their installed form: rendered with these test settings.
cfg="$tmp/config.local"
printf 'WORKTREE_BASE="%s"\nINTEGRATION_BRANCH="dev"\n' "$WT" > "$cfg"
mkdir -p "$tmp/bin"
CONFIG_LOCAL="$cfg"
# shellcheck source=/dev/null
source "$REPO/scripts/lib.sh"
for s in factory-worktree factory-commit factory-status; do
  render "bin/$s" > "$tmp/bin/$s"
  chmod +x "$tmp/bin/$s"
done
export PATH="$tmp/bin:$PATH"

# A fake hc: it prints $tmp/hc.json, so tests can change which worktrees look
# live. Initially one live terminal inside the "busy" worktree, a finished one
# in "dead" (finished must not count as in use).
printf '{"terminals":[{"address":"t1","state":"live","cwd":"%s"},{"address":"t2","state":"finished","cwd":"%s"}]}' \
  "$WT/repo/busy" "$WT/repo/dead" > "$tmp/hc.json"
cat > "$tmp/bin/hc" <<EOF
#!/usr/bin/env bash
cat "$tmp/hc.json"
EOF
chmod +x "$tmp/bin/hc"
export FACTORY_HC="$tmp/bin/hc"

# The repo under test.
repo="$tmp/repo"
git init -q -b main "$repo"
git -C "$repo" config user.email test@example.com
git -C "$repo" config user.name "Test"
git -C "$repo" commit -q --allow-empty -m "base"

# --- new / done ---------------------------------------------------------------
out="$(cd "$repo" && factory-worktree new fix-parser)"
w1="$WT/repo/fix-parser"
if [ "$out" = "$w1" ] && [ -d "$w1" ]; then ok_t "new creates the worktree and prints the path"
else bad_t "new: got '$out'"; fi
if [ "$(git -C "$w1" rev-parse --abbrev-ref HEAD)" = "factory/fix-parser" ]; then ok_t "new: on branch factory/fix-parser"
else bad_t "new: branch $(git -C "$w1" rev-parse --abbrev-ref HEAD)"; fi
if [ "$(git -C "$w1" log -1 --format=%s)" = "base" ]; then ok_t "new: based on the default branch"
else bad_t "new: wrong base commit"; fi

if (cd "$repo" && factory-worktree done fix-parser) >/dev/null 2>&1; then
  bad_t "done refuses before integration"
else ok_t "done refuses before integration"; fi

# --- commit: message cleaning + clean integration -----------------------------
(cd "$w1" && echo hi > a.txt && factory-commit -m 'Add a.txt

Co-Authored-By: Claude <noreply@anthropic.com>

Generated with Claude Code

🤖') >/dev/null || bad_t "factory-commit exited nonzero"
body="$(git -C "$w1" log -1 --format=%B)"
if printf '%s' "$body" | grep -qi -e 'co-authored-by' -e 'generated with' -e '🤖'; then
  bad_t "commit message cleaned of signatures"
else ok_t "commit message cleaned of signatures"; fi
if [ "$(git -C "$w1" log -1 --format=%s)" = "Add a.txt" ]; then ok_t "commit subject kept"
else bad_t "commit subject: $(git -C "$w1" log -1 --format=%s)"; fi
if git -C "$repo" show-ref --verify --quiet refs/heads/dev \
   && git -C "$repo" merge-base --is-ancestor factory/fix-parser dev; then
  ok_t "integrated into dev"
else bad_t "not integrated into dev"; fi
if [ "$(git -C "$w1" rev-parse --abbrev-ref HEAD)" = "factory/fix-parser" ]; then
  ok_t "back on the task branch after integrating"
else bad_t "not back on the task branch"; fi
if [ -z "$(git -C "$w1" status --porcelain)" ]; then ok_t "worktree clean after commit"
else bad_t "worktree dirty after commit"; fi

# --- list / status ------------------------------------------------------------
out="$(cd "$repo" && factory-worktree list)"
for want in "fix-parser" "factory/fix-parser" "dirty:0" "Add a.txt" "$w1"; do
  if grep -qF -- "$want" <<<"$out"; then ok_t "list shows: $want"
  else bad_t "list missing: $want"; fi
done
line="$(grep -E '^[[:space:]]*fix-parser[[:space:]]' <<<"$out" | head -n 1)"
if grep -q 'integrated' <<<"$line" && ! grep -q 'not integrated' <<<"$line"; then
  ok_t "list: fix-parser integrated (not 'not integrated')"
else bad_t "list: integration state of fix-parser"; fi
out="$(factory-status)"
if grep -q '^repo:' <<<"$out" && grep -q 'fix-parser' <<<"$out"; then
  ok_t "factory-status groups by repo"
else bad_t "factory-status output"; fi

if (cd "$repo" && factory-worktree done fix-parser) >/dev/null; then
  ok_t "done after integration"
else bad_t "done after integration failed"; fi
if [ ! -e "$w1" ] && ! git -C "$repo" show-ref --verify --quiet refs/heads/factory/fix-parser; then
  ok_t "done removes worktree and branch"
else bad_t "done left something behind"; fi

# --- conflict path ------------------------------------------------------------
(cd "$repo" && factory-worktree new other-task) >/dev/null
w2="$WT/repo/other-task"
(cd "$w2" && echo "version B" > shared.txt && factory-commit -m "Other task takes shared.txt") >/dev/null \
  || bad_t "other-task factory-commit"
dev_before="$(git -C "$repo" rev-parse dev)"

(cd "$repo" && factory-worktree new conflict-task) >/dev/null
w3="$WT/repo/conflict-task"
set +e
(cd "$w3" && echo "version A" > shared.txt && factory-commit -m "Conflicting change") >"$tmp/conflict.out" 2>&1
rc=$?
set -e
if [ "$rc" = 2 ]; then ok_t "conflict exits 2"; else bad_t "conflict exit code: $rc"; fi
if grep -q 'shared.txt' "$tmp/conflict.out" && grep -qi 'git merge dev' "$tmp/conflict.out"; then
  ok_t "conflict lists files and instructions"
else bad_t "conflict output missing details"; fi
if [ "$(git -C "$repo" rev-parse dev)" = "$dev_before" ]; then ok_t "dev untouched after conflict"
else bad_t "dev changed after conflict"; fi
if [ "$(git -C "$w3" rev-parse --abbrev-ref HEAD)" = "factory/conflict-task" ] \
   && [ -z "$(git -C "$w3" status --porcelain)" ]; then
  ok_t "worktree back on the task branch, clean"
else bad_t "worktree state after conflict"; fi

# resolve in the worktree, then retry factory-commit
set +e
(cd "$w3" && git merge dev) >"$tmp/merge.out" 2>&1
mrc=$?
set -e
if [ "$mrc" != 0 ]; then ok_t "git merge dev conflicts as expected"
else bad_t "git merge dev should have conflicted"; fi
(cd "$w3" && echo resolved > shared.txt && git add -A \
  && factory-commit -m "Resolve conflict with dev") >"$tmp/retry.out" 2>&1 \
  || bad_t "retry factory-commit failed"
if git -C "$repo" show-ref --verify --quiet refs/heads/dev \
   && [ "$(git -C "$repo" show dev:shared.txt)" = "resolved" ]; then
  ok_t "retry integrates the resolution"
else bad_t "retry did not integrate the resolution"; fi
(cd "$repo" && factory-worktree done conflict-task) >/dev/null \
  && ok_t "done conflict-task" || bad_t "done conflict-task"
(cd "$repo" && factory-worktree done other-task) >/dev/null \
  && ok_t "done other-task" || bad_t "done other-task"

# --- prune: in use vs dead vs dirty -------------------------------------------
(cd "$repo" && factory-worktree new busy) >/dev/null
(cd "$repo" && factory-worktree new dead) >/dev/null
# dead has unmerged work of its own, so its branch must survive the prune
(cd "$WT/repo/dead" && echo d > d.txt && git add d.txt && git commit -q -m "dead work")
(cd "$repo" && factory-worktree new dirtywt) >/dev/null
(cd "$WT/repo/dirtywt" && echo x > uncommitted.txt)
out="$(cd "$repo" && factory-worktree prune --dry-run 2>/dev/null)"
if grep -qF -- "would remove: $WT/repo/dead" <<<"$out"; then ok_t "prune --dry-run lists the dead worktree"
else bad_t "prune --dry-run output"; fi
if grep -qF -- "would remove: $WT/repo/busy" <<<"$out"; then bad_t "prune offers the in-use worktree"
else ok_t "prune skips the in-use worktree"; fi
if grep -qF -- "would remove: $WT/repo/dirtywt" <<<"$out"; then bad_t "prune offers the dirty worktree"
else ok_t "prune skips the dirty worktree"; fi
out="$(printf 'y\n' | (cd "$repo" && factory-worktree prune) 2>"$tmp/prune.err")"
if [ ! -e "$WT/repo/dead" ]; then ok_t "prune removes the dead worktree"
else bad_t "prune kept the dead worktree"; fi
if [ -d "$WT/repo/busy" ] && [ -d "$WT/repo/dirtywt" ]; then ok_t "prune keeps in-use and dirty worktrees"
else bad_t "prune removed too much"; fi
if git -C "$repo" show-ref --verify --quiet refs/heads/factory/dead; then
  ok_t "prune keeps the unintegrated branch"
else bad_t "prune deleted an unintegrated branch"; fi

# --- guardrail: integration branch checked out in the main worktree -----------
(cd "$repo" && git checkout -q dev)
(cd "$repo" && factory-worktree new guard-task) >/dev/null
set +e
out="$(cd "$WT/repo/guard-task" && echo g > g.txt && factory-commit -m "Guardrail change")"
grc=$?
set -e
if [ "$grc" = 0 ] && grep -qi 'skipping integration' <<<"$out"; then
  ok_t "guardrail skips integration with a notice"
else bad_t "guardrail: rc=$grc out=$out"; fi
if git -C "$repo" merge-base --is-ancestor factory/guard-task dev 2>/dev/null; then
  bad_t "guardrail must not touch dev"
else ok_t "dev untouched under the guardrail"; fi
if [ "$(git -C "$WT/repo/guard-task" log -1 --format=%s)" = "Guardrail change" ]; then
  ok_t "commit still landed on the task branch"
else bad_t "no commit on the task branch under the guardrail"; fi
(cd "$repo" && git checkout -q main)
out="$(cd "$WT/repo/guard-task" && factory-commit -m "retry")"
if git -C "$repo" merge-base --is-ancestor factory/guard-task dev; then
  ok_t "retry after skip integrates"
else bad_t "retry after skip failed: $out"; fi
(cd "$repo" && factory-worktree done guard-task) >/dev/null \
  && ok_t "done guard-task" || bad_t "done guard-task"

# --- status "in use" + safety when hc is unavailable --------------------------
out="$(factory-status repo)"
line="$(grep -E '^[[:space:]]*busy[[:space:]]' <<<"$out" | head -n 1)"
if grep -q 'in use' <<<"$line" && ! grep -q 'in use ?' <<<"$line"; then
  ok_t "status marks the in-use worktree (not 'in use ?')"
else bad_t "status in-use marking"; fi
out="$(cd "$repo" && FACTORY_HC=/nonexistent factory-worktree prune --dry-run 2>/dev/null)"
if grep -qF -- "unchecked: $WT/repo/busy" <<<"$out"; then ok_t "prune is safe when hc is unavailable"
else bad_t "hc-unavailable handling"; fi

# --- guards: dirty, detached HEAD, ignored files, --force, '#' messages -------
(cd "$repo" && factory-worktree new g1) >/dev/null
w="$WT/repo/g1"
(cd "$w" && echo u > u.txt)
if (cd "$repo" && factory-worktree done g1) >/dev/null 2>&1; then
  bad_t "done refuses on a dirty worktree"
else ok_t "done refuses on a dirty worktree"; fi
(cd "$w" && rm u.txt)

(cd "$w" && echo d > d.txt && git add d.txt && git commit -q -m "detached work" && git checkout -q --detach HEAD)
if (cd "$repo" && factory-worktree done g1) >/dev/null 2>&1; then
  bad_t "done refuses on a detached unintegrated HEAD"
else ok_t "done refuses on a detached unintegrated HEAD"; fi
(cd "$w" && git checkout -q factory/g1)

(cd "$w" && echo h > h.txt && git add h.txt && factory-commit -m '#123 fix the parser') >/dev/null 2>&1 \
  || bad_t "factory-commit with a '#' message"
if [ "$(git -C "$w" log -1 --format=%s)" = "#123 fix the parser" ]; then
  ok_t "'#' message kept verbatim"
else bad_t "'#' message became: $(git -C "$w" log -1 --format=%s)"; fi

(cd "$w" && echo secret > .env && printf '.env\n' > .gitignore && git add .gitignore && git commit -q -m "ignore .env")
if (cd "$repo" && factory-worktree done g1) >/dev/null 2>&1; then
  bad_t "done refuses on a blocked ignored file (.env)"
else ok_t "done refuses on a blocked ignored file (.env)"; fi
out="$(cd "$repo" && factory-worktree prune --dry-run 2>/dev/null)"
if grep -qF -- "ignored:   $w" <<<"$out"; then ok_t "prune flags the ignored-file worktree"
else bad_t "prune ignored-file handling"; fi
out="$(cd "$repo" && factory-worktree done g1 --force 2>&1)"
if grep -qi 'recover with' <<<"$out"; then ok_t "--force prints a recovery hint"
else bad_t "--force warning: $out"; fi
if [ ! -e "$w" ]; then ok_t "--force removed the worktree"
else bad_t "--force did not remove the worktree"; fi

# a tab in a commit subject must not shift the columns of the in-use check
(cd "$repo" && factory-worktree new g2) >/dev/null
w2="$WT/repo/g2"
(cd "$w2" && printf 'x\n' > x.txt && git add x.txt && git commit -q -m "$(printf 'subject with a tab\there')")
printf '{"terminals":[{"address":"t9","state":"live","cwd":"%s"}]}' "$w2" > "$tmp/hc.json"
out="$(cd "$repo" && factory-worktree prune --dry-run 2>/dev/null)"
if grep -qF -- "would remove: $w2" <<<"$out"; then
  bad_t "a tab in the subject must not defeat the in-use guard"
else ok_t "in-use guard holds with a tab in the subject"; fi
if grep -qF -- "in use:    $w2" <<<"$out"; then ok_t "g2 listed as in use"
else bad_t "g2 not listed as in use"; fi
out="$(cd "$repo" && factory-worktree list --json 2>/dev/null)"
if python3 -I -c 'import json,sys; rows = json.load(sys.stdin); sys.exit(0 if isinstance(rows, list) and rows and "slug" in rows[0] else 1)' <<<"$out"; then
  ok_t "list --json parses"
else bad_t "list --json output"; fi
# back to the normal picture: busy live, dead finished
printf '{"terminals":[{"address":"t1","state":"live","cwd":"%s"},{"address":"t2","state":"finished","cwd":"%s"}]}' \
  "$WT/repo/busy" "$WT/repo/dead" > "$tmp/hc.json"

# a repository sharing the same name cannot remove another repo's worktree
mkdir -p "$tmp/nest"
repo_b="$tmp/nest/repo"
git init -q -b main "$repo_b"
git -C "$repo_b" config user.email test@example.com
git -C "$repo_b" config user.name "Test"
git -C "$repo_b" commit -q --allow-empty -m "base b"
if (cd "$repo_b" && factory-worktree done g2 --force) >/dev/null 2>&1; then
  bad_t "same-name repo: done should refuse"
else
  if [ -d "$w2" ]; then ok_t "same-name repo cannot remove another repo's worktree"
  else bad_t "same-name repo removed another repo's worktree"; fi
fi
(cd "$w2" && factory-commit -m "integrate g2") >/dev/null 2>&1 \
  && (cd "$repo" && factory-worktree done g2) >/dev/null \
  && ok_t "g2 cleaned up" || bad_t "g2 cleanup"

# --- round 3 guards: dangling prune, real signatures, --delete-ignored -------
(cd "$repo" && factory-worktree new g3) >/dev/null
w3="$WT/repo/g3"
(cd "$w3" && echo d > d3.txt && git add d3.txt && git commit -q -m "detached only" \
  && git checkout -q --detach HEAD && echo d2 > d3b.txt && git add d3b.txt && git commit -q -m "only on detached head")
out="$(cd "$repo" && factory-worktree prune --dry-run 2>/dev/null)"
if grep -qF -- "dangling:  $w3" <<<"$out" && ! grep -qF -- "would remove: $w3" <<<"$out"; then
  ok_t "prune flags a dangling detached HEAD and does not offer it"
else bad_t "prune dangling handling"; fi
out="$(printf 'y\n' | (cd "$repo" && factory-worktree prune) 2>/dev/null)"
if grep -qF -- "dangling:  $w3" <<<"$out" && [ -d "$w3" ]; then
  ok_t "prune keeps the dangling worktree on y"
else bad_t "prune removed or ignored the dangling worktree"; fi
out="$(cd "$repo" && factory-worktree done g3 --force 2>&1)"
if grep -q 'rescue-g3' <<<"$out" && grep -q 'recover with' <<<"$out"; then
  ok_t "--force prints HEAD and branch recovery hints for a detached worktree"
else bad_t "--force detached hint: $out"; fi
[ ! -e "$w3" ] && ok_t "--force removed the dangling worktree" || bad_t "g3 still there"

(cd "$repo" && factory-worktree new g4) >/dev/null
w4="$WT/repo/g4"
(cd "$w4" && echo local > .env && printf '.env\n' > .gitignore \
  && factory-commit -m 'Real signature forms

🤖 Generated with [Claude Code](https://claude.com/claude-code)

🤖 Co-Authored-By: Claude <noreply@anthropic.com>' >/dev/null) 2>/dev/null
body="$(git -C "$w4" log -1 --format=%B)"
if printf '%s' "$body" | grep -qi -e 'co-authored-by' -e 'generated with' -e 'claude.com' -e '🤖'; then
  bad_t "real signature forms (bracketed, emoji-prefixed) stripped"
else ok_t "real signature forms (bracketed, emoji-prefixed) stripped"; fi
if [ "$(git -C "$w4" log -1 --format=%s)" = "Real signature forms" ]; then
  ok_t "subject kept with the real signature forms"
else bad_t "subject with real forms: $(git -C "$w4" log -1 --format=%s)"; fi
if (cd "$repo" && factory-worktree done g4) >/dev/null 2>&1; then
  bad_t "done refuses while .env is present"
else ok_t "done refuses while .env is present"; fi
if (cd "$repo" && factory-worktree done g4 --delete-ignored) >/dev/null 2>&1; then
  ok_t "--delete-ignored removes the worktree without --force"
else bad_t "--delete-ignored failed"; fi

git -C "$repo" config status.showUntrackedFiles no
(cd "$repo" && factory-worktree new g5) >/dev/null
w5="$WT/repo/g5"
(cd "$w5" && mkdir -p sub && printf '.env5\n' > sub/.gitignore && echo s5 > sub/.env5 \
  && factory-commit -m "ignore env5") >/dev/null 2>&1
if (cd "$repo" && factory-worktree done g5) >/dev/null 2>&1; then
  bad_t "ignored-file guard holds with status.showUntrackedFiles=no"
else ok_t "ignored-file guard holds with status.showUntrackedFiles=no"; fi
git -C "$repo" config --unset status.showUntrackedFiles
(cd "$repo" && factory-worktree done g5 --delete-ignored) >/dev/null 2>&1 \
  && ok_t "g5 cleaned up" || bad_t "g5 cleanup"

# no upstream tracking, tested where it can actually happen: a repo whose
# default branch exists only as origin/main (the base-ref fallback path)
git init --bare -q "$tmp/origin.git"
git -C "$repo" push -q "$tmp/origin.git" main
repo3="$tmp/repo3"
git init -q -b trunk "$repo3"
git -C "$repo3" config user.email test@example.com
git -C "$repo3" config user.name "Test"
git -C "$repo3" commit -q --allow-empty -m "base 3"
git -C "$repo3" remote add origin "$tmp/origin.git"
git -C "$repo3" fetch -q origin
git -C "$repo3" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
(cd "$repo3" && factory-worktree new g9) >/dev/null
if [ -z "$(git -C "$repo3" config branch.factory/g9.remote)" ] \
   && [ -z "$(git -C "$repo" config branch.dev.remote)" ]; then
  ok_t "no upstream tracking on task or integration branches (origin-only default branch)"
else bad_t "upstream tracking leaked onto a branch"; fi
(cd "$repo3" && factory-worktree done g9 --force) >/dev/null 2>&1 && ok_t "g9 cleaned up" || bad_t "g9 cleanup"

# a second, differently-named repo: status --json scope + the post-prompt recheck
repo2="$tmp/repo2"
git init -q -b main "$repo2"
git -C "$repo2" config user.email test@example.com
git -C "$repo2" config user.name "Test"
git -C "$repo2" commit -q --allow-empty -m "base 2"
(cd "$repo2" && factory-worktree new g6) >/dev/null
out="$(cd "$repo" && factory-status --json 2>/dev/null)"
if python3 -I -c 'import json,sys; rows = json.load(sys.stdin); sys.exit(0 if any(r["repo"] == "repo2" for r in rows) else 1)' <<<"$out"; then
  ok_t "factory-status --json with no repo arg lists all repos"
else bad_t "factory-status --json scope"; fi
(cd "$WT/repo2/g6" && factory-commit -m "bootstrap g6") >/dev/null 2>&1
(cd "$repo2" && factory-worktree done g6) >/dev/null 2>&1 && ok_t "g6 cleaned up" || bad_t "g6 cleanup"

(cd "$repo2" && factory-worktree new g7) >/dev/null
w7="$WT/repo2/g7"
cp "$tmp/bin/hc" "$tmp/bin/hc.bak"
cat > "$tmp/bin/hc" <<EOF
#!/usr/bin/env bash
n="\$(cat "$tmp/hc.count" 2>/dev/null || echo 0)"
n=\$((n + 1)); printf '%s' "\$n" > "$tmp/hc.count"
if [ "\$n" -ge 2 ]; then
  echo '{"terminals":[{"address":"t7","state":"live","cwd":"'$w7'"}]}'
else
  echo '{"terminals":[]}'
fi
EOF
chmod +x "$tmp/bin/hc"
rm -f "$tmp/hc.count"
out="$(printf 'y\n' | (cd "$repo2" && factory-worktree prune) 2>/dev/null)"
if grep -qF -- "kept:      $w7" <<<"$out" && [ -d "$w7" ]; then
  ok_t "prune re-checks in-use after the prompt (kept)"
else bad_t "post-prompt in-use recheck: $out"; fi
cp "$tmp/bin/hc.bak" "$tmp/bin/hc"
rm -f "$tmp/hc.count"
(cd "$repo2" && factory-worktree done g7) >/dev/null 2>&1 && ok_t "g7 cleaned up" || bad_t "g7 cleanup"

# a worktree whose git status fails must never be offered, and must not end the
# listing (its index is removed to corrupt it)
(cd "$repo" && factory-worktree new g8) >/dev/null
w8="$WT/repo/g8"
printf 'not an index\n' > "$(git -C "$w8" rev-parse --git-path index)"
out="$(cd "$repo" && factory-worktree prune --dry-run 2>/dev/null)"
if ! grep -qF -- "would remove: $w8" <<<"$out"; then
  ok_t "prune never offers a worktree whose git status fails"
else bad_t "offered a worktree with a broken index"; fi
out="$(cd "$repo" && factory-worktree list --json 2>/dev/null)"
if python3 -I -c 'import json,sys; rows = json.load(sys.stdin); r = [x for x in rows if x["slug"] == "g8"]; sys.exit(0 if r and r[0]["dirty"] is None else 1)' <<<"$out"; then
  ok_t "list --json survives a broken worktree (dirty null), listing continues"
else bad_t "list --json with a broken worktree"; fi

# --- concurrent factory-commits serialize on the repository lock -------------
(cd "$repo" && factory-worktree new p1) >/dev/null
(cd "$repo" && factory-worktree new p2) >/dev/null
( cd "$WT/repo/p1" && echo p1 > p1.txt && factory-commit -m "parallel one" ) >"$tmp/p1.out" 2>&1 &
pid1=$!
( cd "$WT/repo/p2" && echo p2 > p2.txt && factory-commit -m "parallel two" ) >"$tmp/p2.out" 2>&1 &
pid2=$!
rc1=0; wait "$pid1" || rc1=$?
rc2=0; wait "$pid2" || rc2=$?
if [ "$rc1" = 0 ] && [ "$rc2" = 0 ] \
   && git -C "$repo" merge-base --is-ancestor factory/p1 refs/heads/dev \
   && git -C "$repo" merge-base --is-ancestor factory/p2 refs/heads/dev; then
  ok_t "concurrent factory-commits both integrate"
else
  bad_t "concurrent factory-commits (rc1=$rc1 rc2=$rc2)"
  sed 's/^/    /' "$tmp/p1.out" "$tmp/p2.out" || true
fi
(cd "$repo" && factory-worktree done p1) >/dev/null && ok_t "p1 cleaned up" || bad_t "p1 cleanup"
(cd "$repo" && factory-worktree done p2) >/dev/null && ok_t "p2 cleaned up" || bad_t "p2 cleanup"

if [ "$fail" = 0 ]; then echo "workflow tests passed"; fi
exit $fail
