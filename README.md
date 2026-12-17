# software-factory

A team of coding agents run through [Herdr](https://herdr.dev) / herdr-core (`hc`).
Reasoning-heavy roles run on Claude Opus. Execution roles run on cheaper
[OpenCode Go](https://opencode.ai/docs/go) models. If Claude is unavailable,
the Opus roles fall back to OpenCode Go automatically.

## Roles and models

| Role | Template | Model | Fallback |
|---|---|---|---|
| Orchestrator | `factory-lead` | Opus | Kimi K3.1 Pro |
| Architect | `factory-architect` | Opus | GLM-5.4 |
| Reviewer | `factory-review` | Opus | Kimi K3.1 Pro |
| Security | `factory-security` | Opus | GLM-5.4 |
| Implementation | `factory-build` | DeepSeek V4.1 Flash | – |
| Release | `factory-release` | DeepSeek V4.1 Flash | – |
| QA | `factory-qa` | GLM-5.3 | – |
| Product | `factory-product` | GLM-5.3 | – |
| UX design | `factory-design` | Kimi K3.1 Pro | – |

## What's in the repo

| Repo path | Installed to | What it is |
|---|---|---|
| `team/` | `$TEAM_DIR` (default `~/software-factory`) | Operating contract (`TEAM.md`) and role descriptions |
| `templates/` | `~/.config/herdr-core/templates/` | `hc` templates: one per role, with model and instructions |
| `bin/factory-agent` | `~/.local/bin/` | Launcher: checks whether Claude is available, otherwise starts OpenCode with the fallback model |
| `skills/factory/` | `~/.claude/skills/factory/` | Skill that teaches Claude Code and OpenCode how to use the team |
| `agents/claude/`, `agents/opencode/` | `~/.claude/agents/`, `~/.config/opencode/agent/` | `factory-lead` as a launchable agent (used by the task queue) |
| `commands/claude/`, `commands/opencode/` | `~/.claude/commands/`, `~/.config/opencode/commands/` | `/factory <goal>` and `/fallback` slash commands |
| `watch/factory-watch`, `systemd/` | `~/.local/bin/`, `~/.config/systemd/user/` | Watcher that moves roles to OpenCode Go when Claude hits its limit mid-task |
| `herdr-tasks/factory-button.py` | edits `~/.config/herdr-app/mods/tasks/main.js` | Adds the one-click **Factory** button to the Herdr task queue |

`scripts/manifest` is the single list of files and where each one is installed.
Each file belongs to a component (`team`, `templates`, `launcher`, `skill`,
`agents`, `commands`); the task queue button is the `button` component. Inside
the repo, the home directory is written as `@HOME@`.

## Quick start

```sh
git clone https://github.com/PeachGB/software-factory.git && cd software-factory
./setup.sh          # or: make setup
```

`setup.sh` does the following:
1. Checks the requirements: `hc`, `claude`, `opencode`, a connected OpenCode Go account, and the Herdr tasks mod.
2. Asks which parts to install.
3. Asks whether to keep the recommended models or choose your own for each role.
4. Saves your answers to `config.local` (gitignored).
5. Shows exactly which files it will write, then installs only after you confirm. Any file it replaces is backed up first.

`./setup.sh --yes` accepts every default without asking. Run `./setup.sh` again at any time to change your answers.

## Settings

`config.defaults` holds the recommended settings: which parts to install, the
team folder (`TEAM_DIR`), the OpenCode path, and the model for each role. `config.local` overrides them. Files
in the repo use `@NAME@` placeholders (for example `@BUILD_MODEL@`), which are
filled in from these settings on install.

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
make check     # compare the repo with what's installed (read-only)
make diff      # the same, with full diffs
make dry-run   # what install would change
make install   # install; any file it replaces is backed up as *.bak-<timestamp>
make pull      # copy files you edited in place back into the repo
make uninstall # remove installed files that still match the repo
make test      # self-tests (never touch installed files, terminals or the task queue)
```

Requirements: `hc` (herdr-core), Claude Code (`claude`), OpenCode at
`~/.opencode/bin/opencode` with OpenCode Go connected, python3.

### Ways to use the team
- **From an agent:** in Claude Code or OpenCode, run `/factory <goal>`, or ask
  it to use a role (for example "use factory-build, then factory-review").
- **From the shell:** `hc run --bg --cwd <repo> factory-lead "<goal>"`.
- **From the Herdr task queue:** open Tasks, pick the project, click **Factory**
  once, then use Start for each task.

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
    queue relaunches it on OpenCode Go (in manual mode, when you press Start).
    The new lead gets the takeover note.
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

To quickly mark Claude as unavailable and force the fallback:
`factory-agent --mark-down opus` (undo with `--mark-up`).
