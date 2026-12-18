#!/usr/bin/env bash
# Workflow tests: factory-worktree / factory-commit / factory-status on a
# temporary git repo, with a temporary WORKTREE_BASE and a fake hc. Never
# touches the real ~/dev/worktrees, real repos, real terminals or the queue.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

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

# A fake hc: one live terminal inside the "busy" worktree, a finished one in
# "dead" (finished must not count as in use).
cat > "$tmp/bin/hc" <<EOF
#!/usr/bin/env bash
echo '{"terminals":[{"address":"t1","state":"live","cwd":"$WT/repo/busy"},{"address":"t2","state":"finished","cwd":"$WT/repo/dead"}]}'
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
for want in "fix-parser" "factory/fix-parser" "dirty:0" "integrated" "Add a.txt" "$w1"; do
  if grep -qF -- "$want" <<<"$out"; then ok_t "list shows: $want"
  else bad_t "list missing: $want"; fi
done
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
if grep -q 'busy' <<<"$out" && grep -q 'in use' <<<"$out"; then ok_t "status marks the in-use worktree"
else bad_t "status in-use marking"; fi
out="$(cd "$repo" && FACTORY_HC=/nonexistent factory-worktree prune --dry-run 2>/dev/null)"
if grep -qF -- "unchecked: $WT/repo/busy" <<<"$out"; then ok_t "prune is safe when hc is unavailable"
else bad_t "hc-unavailable handling"; fi

if [ "$fail" = 0 ]; then echo "workflow tests passed"; fi
exit $fail
