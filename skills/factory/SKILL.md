---
name: factory
description: Delegate work to the software-factory team of agents through herdr-core (hc). Use when the user asks to delegate, launch or coordinate agents, use the factory team or a factory-* role (lead, architect, build, qa, review, security, design, product, release), or run work in parallel with hc / herdr-core.
---

# Software factory via herdr-core (`hc`)

The factory is a set of `hc` templates in `~/.config/herdr-core/templates/factory-*.md`.
Each one launches an interactive agent with a role prompt; all roles follow the
contract in `@HOME@/software-factory/TEAM.md`. Full `hc` manual: `hc --skill`.

## Roles and models

| Template | Model | Use for |
|---|---|---|
| `factory-lead` | Opus (Claude Code), fallback Kimi K3.1 Pro | Orchestrating a whole goal: splits work, delegates to the others, integrates |
| `factory-architect` | Opus, fallback GLM-5.4 | Design decisions, interfaces, migration plans, tradeoffs |
| `factory-review` | Opus, fallback Kimi K3.1 Pro | Independent review of a real diff |
| `factory-security` | Opus, fallback GLM-5.4 | Security review of a change |
| `factory-build` | DeepSeek V4.1 Flash (OpenCode Go) | Implementing a well-scoped change |
| `factory-release` | DeepSeek V4.1 Flash | Config, deployment, rollback plans |
| `factory-qa` | GLM-5.3 (OpenCode Go) | Exercising acceptance criteria, regressions |
| `factory-product` | GLM-5.3 | Briefs and acceptance criteria |
| `factory-design` | Kimi K3.1 Pro (OpenCode Go) | UX flows, states, copy, accessibility |

- Cheap-model roles (build, release, qa, product, design) need precise tasks: exact
  scope, relevant paths, acceptance criteria, checks to run.
- Send material output of cheap-model roles through `factory-review` (Opus).
  Never let a role review its own work.
- For a large goal, prefer one `factory-lead`. For a small task, launch single roles
  yourself (e.g. build, then review) to save Opus usage.

## Claude fallback

Opus roles start through `~/.local/bin/factory-agent`, which probes Claude first and
launches OpenCode with the Go fallback model if Claude is unavailable (the probe
result is cached 10 min). If a Claude role hits a usage/rate limit mid-session
(visible in `hc read`), run `factory-agent --mark-down opus`, kill that terminal,
and relaunch the same template with the same task: it will start on the fallback.
`factory-agent --mark-up opus` clears it. Tell the user when a fallback was used.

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
