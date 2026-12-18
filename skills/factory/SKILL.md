---
name: factory
description: Delegate work to the software-factory team of agents through herdr-core (hc). Use when the user asks to delegate, launch or coordinate agents, use the factory team or a factory-* role (lead, architect, build, qa, review, security, design, product, release), or run work in parallel with hc / herdr-core.
---

# Software factory via herdr-core (`hc`)

The factory is a set of `hc` templates in `~/.config/herdr-core/templates/factory-*.md`.
Each one launches an interactive agent with a role prompt; all roles follow the
contract in `@TEAM_DIR@/TEAM.md`. Full `hc` manual: `hc --skill`.

## Roles and models

| Template | Model | Use for |
|---|---|---|
| `factory-lead` | @CLAUDE_NAME@ (Claude Code), fallback @LEAD_FALLBACK_NAME@ | Orchestrating a whole goal: splits work, delegates to the others, integrates |
| `factory-architect` | @CLAUDE_NAME@, fallback @ARCHITECT_FALLBACK_NAME@ | Design decisions, interfaces, migration plans, tradeoffs |
| `factory-review` | @CLAUDE_NAME@, fallback @REVIEW_FALLBACK_NAME@ | Independent review of a real diff |
| `factory-security` | @CLAUDE_NAME@, fallback @SECURITY_FALLBACK_NAME@ | Security review of a change |
| `factory-build` | @BUILD_NAME@ (OpenCode Go) | Implementing a well-scoped change |
| `factory-release` | @RELEASE_NAME@ | Config, deployment, rollback plans |
| `factory-qa` | @QA_NAME@ (OpenCode Go) | Exercising acceptance criteria, regressions |
| `factory-product` | @PRODUCT_NAME@ | Briefs and acceptance criteria |
| `factory-design` | @DESIGN_NAME@ (OpenCode Go) | UX flows, states, copy, accessibility |

- Cheap-model roles (build, release, qa, product, design) need precise tasks: exact
  scope, relevant paths, acceptance criteria, checks to run.
- Send material output of cheap-model roles through `factory-review` (@CLAUDE_NAME@).
  Never let a role review its own work.
- For a large goal, prefer one `factory-lead`. For a small task, launch single roles
  yourself (e.g. build, then review) to save @CLAUDE_NAME@ usage.

## Task workflow

When the workflow commands are installed (the `workflow` component), run each task in its own worktree unless the repository says otherwise:

- Start with `factory-worktree new <slug>` (slug from the task title, e.g. `fix-parser`), which creates `~/dev/worktrees/<repo>/<slug>` on branch `factory/<slug>`. Work only in the path it prints; launch role agents with `--cwd <that path>` and run checks there.
- Checks green → `factory-commit -m '<message>'` in the worktree (commits and auto-integrates into the integration branch, `@INTEGRATION_BRANCH@`).
- `factory-worktree done <slug>` from outside the worktree removes it and its branch after integration.
- If `factory-commit` exits 2: in the worktree `git merge @INTEGRATION_BRANCH@`, resolve the conflicts, run the checks again, call `factory-commit` again. At most 2 resolution rounds; then leave the branch in place and report "needs you". Conflict resolution counts as a material change: send it through factory-review before integrating.
- If `factory-commit` printed "skipping integration" (exit 0): when the notice names the repo's main worktree, merge the task branch into `@INTEGRATION_BRANCH@` there yourself; when it names another task worktree, run `factory-commit` again a moment later.

`factory-worktree prune [--dry-run]` removes worktrees of dead tasks; `factory-status [<repo>]` and `factory-worktree list` give the state overview: slug, path, branch, dirty files, last commit, integrated or not, and "in use" (a live hc terminal is inside it).

## Claude fallback

@CLAUDE_NAME@ roles start through `~/.local/bin/factory-agent`, which probes Claude first and
launches OpenCode with the Go fallback model if Claude is unavailable (the probe
result is cached 10 min).

If a Claude role hits its usage limit mid-task, the watcher (`factory-watch`) moves
it to OpenCode Go: it relaunches the role as `<name>-go` with a takeover note and
tells its parent; a task-queue lead goes back to the queue and is relaunched on Go.
If you are told a role was replaced, use the new terminal from then on. An agent
that takes over must adopt the previous one's running agents (named in its note). It also continues in the task's worktree when one was left open (`factory-status` lists them).
Manual fallback, e.g. when a role is stuck: `factory-watch fallback <name> --dry-run`,
then `--yes` (`--all` for every Claude role; `--undo` to use Claude again for new
launches). `factory-watch status` lists factory terminals. Tell the user when a
fallback was used.

## Launch

Always `--bg`, a unique `--name`, an explicit `--cwd`, and the task in the `run`
call itself (a send to a booting agent can be lost):

```sh
hc run --bg --json --name build-auth --cwd /path/to/repo factory-build \
  "Task: ... Scope: ... Acceptance: ... Do not start other agents. Report with hc send $HC_TERMINAL_ID when done or stuck."
```

- Check `first_message.sent` in the JSON. If false, `hc read <name>` first, resolve
  any dialog (e.g. `hc keys <name> down enter`), then send. Never resend blindly.
- Do not let children start more agents unless you assign that (only `factory-lead`
  delegates by design).
- If `$HC_TERMINAL_ID` is empty you are not inside Herdr: add `--no-parent` and drop
  the "hc send" instruction; collect results with `hc wait` + `hc read` instead.

## Follow up

```sh
hc wait <name>            # until it stops working (use instead of sleep)
hc read <name> --lines 80 # its screen/history
hc send <name> "..."      # steer it or answer a question
hc ls --table             # live terminals
hc kill <name>; hc rm <name>   # clean up when finished
```

Children report back into your terminal via `hc send`, and hc also notes their exit.
Tell the user each terminal's name so they can watch with `hc attach <name>`.
Summarize results with evidence; don't claim checks passed unless a role ran them.
