# software-factory

A team of coding agents run through [Herdr](https://herdr.dev) / herdr-core (`hc`).
Reasoning-heavy roles run on Claude Opus. Execution roles run on cheaper
[OpenCode Go](https://opencode.ai/docs/go) models. If Claude is unavailable,
the Opus roles start on OpenCode Go instead. If Claude runs out **in the middle of
a task**, a watcher moves the affected role to OpenCode Go
(see [When Claude hits its limit mid-task](#when-claude-hits-its-limit-mid-task)).

## Roles and models

| Role | Template | Model | Fallback |
|---|---|---|---|
| Orchestrator | `factory-lead` | Opus | GLM-5.3 |
| Architect | `factory-architect` | Opus | GLM-5.3 |
| Reviewer | `factory-review` | Opus | GLM-5.3 |
| Security | `factory-security` | Opus | Step-5 |
| Implementation | `factory-build` | DeepSeek V4.1 Flash | – |
| Release | `factory-release` | DeepSeek V4.1 Flash | – |
| QA | `factory-qa` | GLM-5.3 | – |
| Product | `factory-product` | GLM-5.3 | – |
| UX design | `factory-design` | Qwen3.7 Plus | – |

Fallbacks are picked for allowance efficiency: GLM-5.3 costs about 4.5x less
of the monthly OpenCode Go allowance than Kimi K3.1 Pro per session, and
Step-5 is a recent featured flagship. `models.json` holds the suggestions with
their trade-offs; quality between models is not benchmarked here.

## What's in the repo

| Repo path | Installed to | What it is |
|---|---|---|
| `team/` | `$TEAM_DIR` (default `~/software-factory`) | Operating contract (`TEAM.md`) and role descriptions |
| `templates/` | `~/.config/herdr-core/templates/` | `hc` templates: one per role, with model and instructions |
| `bin/factory-agent` | `~/.local/bin/` | Launcher: checks whether Claude is available, otherwise starts OpenCode with the fallback model |
| `bin/factory-worktree`, `bin/factory-commit`, `bin/factory-status` | `~/.local/bin/` | Task workflow: per-task git worktrees under `~/dev/worktrees/<repo>/<slug>`, clean commits, integration into the integration branch |
| `skills/factory/` | `~/.claude/skills/factory/` | Skill that teaches Claude Code and OpenCode how to use the team |
| `agents/claude/`, `agents/opencode/` | `~/.claude/agents/`, `~/.config/opencode/agent/` | `factory-lead` as a launchable agent (used by the task queue) |
| `commands/claude/`, `commands/opencode/` | `~/.claude/commands/`, `~/.config/opencode/commands/` | `/factory <goal>` and `/fallback` slash commands |
| `watch/factory-watch`, `systemd/` | `~/.local/bin/`, `~/.config/systemd/user/` | Watcher that moves roles to OpenCode Go when Claude hits its limit mid-task |
| `herdr-tasks/factory-button.py` | edits `~/.config/herdr-app/mods/tasks/main.js` | Adds the one-click **Factory** button to the Herdr task queue |
| `config.defaults` | (read by the scripts) | Recommended settings; your choices go to `config.local` (gitignored) |
| `scripts/` | – | `install`, `check`, `pull`, `uninstall`, `test`, and `manifest` |
| `tests/` | – | Watcher tests with fake `hc` / `herdr-task` / `factory-agent` |

`scripts/manifest` is the single list of files and where each one is installed.
Each file belongs to a component (`team`, `templates`, `launcher`, `skill`,
`agents`, `commands`, `watcher`, `workflow`); the task queue button is the `button`
component. Inside the repo, the home directory is written as `@HOME@`.

## Quick start

```sh
git clone https://github.com/PeachGB/software-factory.git
cd software-factory
./setup.sh          # or: make setup
```

Run it from the repo folder (or `make -C <repo folder> setup` from anywhere).

`setup.sh` does the following:
1. Checks the requirements: `hc`, `claude`, `opencode`, a connected OpenCode Go account, and the Herdr tasks mod.
2. Asks which parts to install.
3. Asks whether to keep the recommended models or choose your own for each role.
4. Saves your answers to `config.local` (gitignored).
5. Shows exactly which files it will write, then installs only after you confirm. Any file it replaces is backed up first.

`./setup.sh --yes` accepts every default without asking. When you customize
models, each role shows numbered suggestions from `models.json` with a one-line
pro/con and a cost column (`$` = allowance per session: `$` under 0.3% of your
monthly OpenCode Go allowance, `$$$$$` over 4%).

To update an existing installation without questions: `./setup.sh update` (or
`make update`). It keeps your settings and install locations, warns about
components added since your setup, and installs. `./setup.sh update --dry-run`
only shows what would change.

### Updating

Pull the repo and run `./setup.sh` again. On an existing installation it:
- **keeps your install locations without asking** (for example the team folder).
  It reads them from `config.local`, or from the installed templates if you
  installed before `setup.sh` existed. Use `./setup.sh --reconfigure` to change them;
- uses your previous answers (parts and models) as the defaults;
- offers components added since your last setup (for example the watcher), with
  "yes" as the default;
- only replaces files that changed, backing each one up as `*.bak-<timestamp>`;
- reloads systemd and restarts the watcher if it's running.

It's safe while factory agents are running: they keep the version they started
with, and only roles launched afterwards use the new files.

## Settings

`config.defaults` holds the recommended settings:
- which parts to install;
- the team folder (`TEAM_DIR`);
- the OpenCode path;
- the model for each role;
- the watcher's settings (`WATCH_AUTO`, `WATCH_INTERVAL`, `WATCH_IDLE_EXIT`,
  `WATCH_MAX_HANDOVERS`, `WATCH_NOTIFY`);
- the task workflow's settings (`WORKTREE_BASE`, `INTEGRATION_BRANCH`);

`config.local`, written by `setup.sh`, overrides them. You can also edit it by
hand and run `make install`. Files in the repo use `@NAME@` placeholders (for
example `@BUILD_MODEL@`), which are filled in from these settings on install.

### Portability

The repo contains no user names or machine paths, and `make test` fails if one gets in.
- Paths are filled in when someone runs setup, from *their* `$HOME` and `command -v`.
- Inside installed markdown, the team folder is written as `~/...` when it's under your home, so the docs never contain a user name.
- The `command:` lines of the hc templates use full paths, because hc may not have OpenCode on its `PATH`.
- `factory-agent` looks for OpenCode each time it runs: `$FACTORY_OPENCODE`, then the path chosen at setup, then `opencode` on `PATH`, then `~/.opencode/bin/opencode`.

If you change `TEAM_DIR` later, `setup.sh` offers to remove the unmodified copies left in the old folder.

## Usage

```sh
make setup     # interactive setup (same as ./setup.sh)
make update    # update an existing install with the saved settings, no questions
make check     # compare the repo with what's installed (read-only)
make diff      # the same, with full diffs
make dry-run   # what install would change
make install   # install; any file it replaces is backed up as *.bak-<timestamp>
make pull      # copy files you edited in place back into the repo
make uninstall # stop the watcher; remove installed files that still match the repo
make test      # self-tests (never touch installed files, terminals or the task queue)
```

Requirements:
- `hc` (herdr-core);
- Claude Code (`claude`);
- OpenCode with OpenCode Go connected;
- python3;
- for the watcher: systemd (user services). `notify-send` is optional, for notifications.

### Ways to use the team
- **From an agent:** in Claude Code or OpenCode, run `/factory <goal>`, or ask
  it to use a role (for example "use factory-build, then factory-review").
- **From the shell:** `hc run --bg --cwd <repo> factory-lead "<goal>"`.
- **From the Herdr task queue:** open Tasks, pick the project, click **Factory**
  once, then use Start for each task.
- **Task workflow** (when the `workflow` component is installed): every factory
  task runs in its own worktree — `factory-worktree new <slug>` … work …
  `factory-commit -m '<message>'` (integrates into the integration branch,
  `dev` by default) … `factory-worktree done <slug>`;
  `factory-status` shows them all.

## When Claude hits its limit mid-task

`factory-agent` checks Claude before launching a role. The watcher
(`factory-watch`) covers the case where Claude runs out **during** a task:

- **Starts on demand.** `factory-agent` starts the watcher (a systemd user
  service) whenever it launches a role on Claude. The watcher stops on its own
  after `WATCH_IDLE_EXIT` seconds with nothing to watch, and doesn't start at login.
- **Watches only factory terminals.** `factory-agent` labels them
  `factory.engine=claude|go`, and the watcher looks at the Claude ones. Your own
  Claude sessions are never touched.
- **Detects the limit.** A terminal counts as limited when it's not working and
  Claude's limit message is at the end of its screen. Known messages:
  `watch/limit-samples.txt`.
- **Hands the role over.** It first marks Claude as unavailable, then:
  - **Role started by the lead or by you:** relaunches it as `<name>-go` with the
    same template, folder and parent, plus a takeover note (the original task, its
    last screen, "check `git diff`"). It tells the parent and closes the old terminal.
  - **Lead that has running agents:** relaunches it the same way. The old lead
    stays open, so its agents don't die with it, until they finish. If it tries
    to resume after the reset, it's interrupted.
  - **Task-queue lead:** the task goes back to the front of the queue and the
    watcher starts it again through the queue, on OpenCode Go. (The queue itself
    only auto-launches after a *completed* run, so the watcher does this step.)
    In manual mode it waits for your Start. The new lead gets the takeover note,
    built when it is sent so it names the agents still running at that moment.
- **Limits and notices.** It sends a desktop notification and logs to
  `~/.local/state/software-factory/watch.log`. It hands over at most
  `WATCH_MAX_HANDOVERS` times per task. With `WATCH_AUTO=0` it only notifies.

**Manual fallback**, for example when a role is stuck: `/fallback` in OpenCode or
Claude Code, or from a shell:

```sh
factory-watch status                     # factory terminals: role, engine, limited?
factory-watch fallback <name> --dry-run  # what it would do
factory-watch fallback <name> --yes      # do it (--all: every Claude role)
factory-watch fallback --undo            # new launches use Claude again
factory-watch log
```

When Claude itself is out, use `/fallback` from OpenCode: a Claude session can't
answer until the limit resets.

## Development workflow

1. Edit the files in the repo.
2. Run `make diff` to review the changes against what's installed.
3. Run `make install`.
4. If you edited an installed file directly instead, run `make pull`, then
   `git diff`. Only the lines you changed are copied back. Your paths in those
   lines become `@TEAM_DIR@` / `@HOME@` again, and placeholders on lines you
   didn't touch are kept.

To add a file, add a line to `scripts/manifest`. To make a new value configurable, add it to
`config.defaults` and to `VARS` in `scripts/lib.sh`, and ask for it in `setup.sh`.
To add a component, also add it to the component loop in `setup.sh`. To change the
model suggestions shown by setup, edit `models.json`.

`make test` runs everything:
- shell syntax checks;
- the task-queue button script on a copy of `main.js`;
- the privacy check (no user paths in the repo);
- an install into a fake home;
- the watcher tests (`python3 tests/test_watch.py`);
- the workflow tests (`tests/test_workflow.sh`, on a temporary git repo);

The watcher tests drive `factory-watch` against fake `hc`, `herdr-task` and
`factory-agent` (`tests/fakes/`), so they never touch real terminals, the queue
or the Claude status. New Claude limit messages go in `watch/limit-samples.txt`.

To make new launches use OpenCode Go without touching running agents:
`factory-agent --mark-down opus` (undo with `factory-watch fallback --undo` or
`factory-agent --mark-up opus`).
