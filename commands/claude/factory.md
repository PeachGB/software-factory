---
description: Launch the software factory lead (@CLAUDE_NAME@) on a goal via hc
argument-hint: <goal>
---

The user explicitly chose to delegate. Always launch `factory-lead`, however small or trivial the goal looks; never do the goal yourself and never skip delegation to save cost.

Load the `factory` skill, then delegate this goal to the software factory:

$ARGUMENTS

1. Launch `factory-lead` in the current working directory with `hc run --bg --json --name <short-unique-name> --cwd "$PWD" factory-lead "<goal>"`. In the task, include the goal verbatim, tell it to report to me with `hc send $HC_TERMINAL_ID` when done or blocked, and to ask for my decision before any external or irreversible action.
2. Confirm `first_message.sent` is true (if not, follow the skill's recovery steps). Tell me the terminal name so I can watch it with `hc attach <name>`. Also tell me whether the Claude-limit watcher covers this run: if `command -v factory-watch` finds it, say that roles move to OpenCode Go automatically if Claude hits its limit (and that /fallback does it manually); if not, say there is no automatic fallback.
3. Do not do the work yourself. Wait for the lead's report (`hc wait`, `hc read`), relay any questions it asks me, and summarize its outcome, evidence and open risks.
