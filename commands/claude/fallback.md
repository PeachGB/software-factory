---
description: Move a software factory role from Claude to OpenCode Go (manual fallback)
argument-hint: [terminal | --all | --undo]
---

Move software factory agents from Claude to OpenCode Go with `factory-watch`. Arguments: $ARGUMENTS

1. If the arguments are empty, run `factory-watch status`, show me the factory terminals (which are limited, working, or part of the task queue), and ask me which one to move (or `--all`). Stop there until I answer.
2. If the arguments are `--undo`, run `factory-watch fallback --undo` and tell me the result.
3. Otherwise run `factory-watch fallback $ARGUMENTS --dry-run` and show me the plan exactly as printed, pointing out any terminal that is still working (it would be interrupted). Ask me to confirm.
4. Only after I confirm, run `factory-watch fallback $ARGUMENTS --yes` and report what happened: the new terminal names, and for task-queue tasks that the queue relaunches them (in manual mode I must press Start).

Don't move, kill or message any terminal yourself; let `factory-watch` do it.
