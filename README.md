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
| `team/` | `~/software-factory/` | Operating contract (`TEAM.md`) and role descriptions |
| `templates/` | `~/.config/herdr-core/templates/` | `hc` templates: one per role, with model and instructions |
| `bin/factory-agent` | `~/.local/bin/` | Launcher: checks whether Claude is available, otherwise starts OpenCode with the fallback model |
| `skills/factory/` | `~/.claude/skills/factory/` | Skill that teaches Claude Code and OpenCode how to use the team |
| `agents/claude/`, `agents/opencode/` | `~/.claude/agents/`, `~/.config/opencode/agent/` | `factory-lead` as a launchable agent (used by the task queue) |
| `commands/claude/`, `commands/opencode/` | `~/.claude/commands/`, `~/.config/opencode/commands/` | `/factory <goal>` slash command |
| `herdr-tasks/factory-button.py` | edits `~/.config/herdr-app/mods/tasks/main.js` | Adds the one-click **Factory** button to the Herdr task queue |

`scripts/manifest` is the single list of files and where each one is installed.
Inside the repo, the home directory is written as `@HOME@`; it is replaced with
`$HOME` on install.

## Usage

```sh
make check     # compare the repo with what's installed (read-only)
make diff      # the same, with full diffs
make dry-run   # what install would change
make install   # install; any file it replaces is backed up as *.bak-<timestamp>
make pull      # copy files you edited in place back into the repo
make uninstall # remove installed files that still match the repo
make test      # self-tests (never touch installed files)
```

Requirements: `hc` (herdr-core), Claude Code (`claude`), OpenCode at
`~/.opencode/bin/opencode` with OpenCode Go connected, python3.

### Ways to use the team
- **From an agent:** in Claude Code or OpenCode, run `/factory <goal>`, or ask
  it to use a role (for example "use factory-build, then factory-review").
- **From the shell:** `hc run --bg --cwd <repo> factory-lead "<goal>"`.
- **From the Herdr task queue:** open Tasks, pick the project, click **Factory**
  once, then use Start for each task.

## Development workflow

1. Edit the files in the repo.
2. Run `make diff` to review the changes against what's installed.
3. Run `make install`.
4. If you edited an installed file directly instead, run `make pull` to copy
   it back into the repo, then `git diff`.

To add a file, add a line to `scripts/manifest`.

To quickly mark Claude as unavailable and force the fallback:
`factory-agent --mark-down opus` (undo with `--mark-up`).
