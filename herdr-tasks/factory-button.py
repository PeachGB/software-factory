"""Add/remove the one-click "Factory" button in the Herdr tasks mod.

The tasks mod's main.js evolves independently, so instead of a fixed patch
this inserts three small blocks next to stable anchors:
  1. the FACTORY_AGENT constant (after the agentoptions import),
  2. the useFactory() method (before setLaunch()),
  3. the button next to the project's Agent picker.

usage: factory-button.py check|apply|remove <main.js> [backup-stamp]
  check   exit 0 if the button is fully installed
  apply   back up main.js to main.js.bak-<stamp>, insert the blocks
  remove  back up main.js to main.js.bak-<stamp>, take the blocks out
"""
import os
import re
import sys

HOME = os.path.expanduser("~")
# Set by scripts/install.sh from config.defaults / config.local.
CLAUDE_MODEL = os.environ.get("CLAUDE_MODEL", "opus")
CLAUDE_NAME = os.environ.get("CLAUDE_NAME", "Opus")
LEAD_FALLBACK = os.environ.get("LEAD_FALLBACK", "opencode-go/kimi-k3.1-pro")

CONST = '''
const FACTORY_AGENT = {
  key: "factory",
  name: "Factory lead",
  run: ["%s/.local/bin/factory-agent", "%s", "%s", "--agent", "factory-lead"],
};''' % (HOME, CLAUDE_MODEL, LEAD_FALLBACK)
CONST_ANCHOR = 'import { loadAgentOptions } from "./agentoptions.js";'

METHOD = '''  useFactory(p, cx) {
    engine.setProjectAgent(p.id, FACTORY_AGENT);
    if (p.pipeline?.enabled) engine.setProjectPipelineEnabled(p.id, false);
    this.pickingAgent = false;
    this.agentOptions = null;
    this.agentOptionsKey = null;
    cx.notify();
  }

'''
METHOD_ANCHOR = '  setLaunch(p, patch, cx) {'

BTN_ANCHOR = '''    const agentBtn = this.btn(t, "project-agent-btn", truncateLabel(fullAgentLabel, 46), (cx) => {
      this.openAgentPicker(p, cx);
    }, { active: this.pickingAgent });'''
BTN = '''
    // One-click "software factory" mode: the queue launches the factory-lead
    // agent (%s via factory-agent, OpenCode Go fallback) as a single agent.
    const isFactory = p.agent?.key === FACTORY_AGENT.key;
    const factoryBtn = this.btn(t, "project-factory-btn", isFactory ? "Factory ✓" : "Factory", (cx) => {
      this.useFactory(p, cx);
    }, { active: isFactory });''' % CLAUDE_NAME

ROW_ANCHOR = '''      .child(div().flex_none().max_w(300).when(Boolean(fullAgentLabel), (el) => el.tooltip(fullAgentLabel)).child(agentBtn))'''
ROW = '''
      .child(div().flex_none().tooltip("Software factory: each task runs factory-lead (%s, falls back to OpenCode Go), which delegates to the factory-* roles. Turns the pipeline off.").child(factoryBtn))''' % CLAUDE_NAME

# (anchor, block, block goes after anchor?)
PIECES = [
    (CONST_ANCHOR, CONST, True),
    (METHOD_ANCHOR, METHOD, False),
    (BTN_ANCHOR, BTN, True),
    (ROW_ANCHOR, ROW, True),
]


# Patterns matching the blocks as installed with ANY settings, so apply can
# replace a button installed with other models and remove works regardless.
ANY = [
    re.compile(r"\nconst FACTORY_AGENT = \{.*?\n\};", re.S),
    re.compile(re.escape(METHOD)),
    re.compile(r"\n    // One-click \"software factory\" mode:.*?\{ active: isFactory \}\);", re.S),
    re.compile(r"\n      \.child\(div\(\)\.flex_none\(\)\.tooltip\(\"Software factory:.*?\.child\(factoryBtn\)\)"),
]


def strip_any(src):
    # every copy, so a duplicate left by an older installer is cleaned up too
    for rx in ANY:
        src = rx.sub("", src)
    return src


def joined(anchor, block, after):
    return anchor + block if after else block + anchor


def check(src):
    # Each block counts as installed wherever it is: other changes to main.js
    # may have moved it away from its anchor.
    return (all(src.count(block) == 1 for _anchor, block, _after in PIECES)
            and src.count("const FACTORY_AGENT = {") == 1)


def main():
    if len(sys.argv) < 3 or sys.argv[1] not in ("check", "apply", "remove"):
        print(__doc__)
        return 2
    cmd, path = sys.argv[1], sys.argv[2]
    stamp = sys.argv[3] if len(sys.argv) > 3 else "manual"
    if not os.path.exists(path):
        print(f"tasks mod not found: {path}", file=sys.stderr)
        return 1
    src = open(path, encoding="utf-8").read()
    if cmd == "check":
        return 0 if check(src) else 1

    if cmd == "apply" and check(src):
        return 0
    out = strip_any(src)
    if cmd == "apply":
        for anchor, block, after in PIECES:
            if out.count(anchor) != 1:
                print(f"anchor not found exactly once, aborting (main.js unchanged):\n{anchor}", file=sys.stderr)
                return 1
            out = out.replace(anchor, joined(anchor, block, after))
    if out == src:
        print("tasks mod: nothing to do")
        return 0
    backup = f"{path}.bak-{stamp}"
    with open(backup, "w", encoding="utf-8") as f:
        f.write(src)
    with open(path + ".tmp", "w", encoding="utf-8") as f:
        f.write(out)
    os.replace(path + ".tmp", path)
    print(f"tasks mod: Factory button {'added' if cmd == 'apply' else 'removed'} (backup {backup})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
