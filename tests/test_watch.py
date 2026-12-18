"""Tests for watch/factory-watch with fake hc / herdr-task / factory-agent.
Never touches real terminals, the real task queue or the real Claude status."""
import importlib.machinery
import importlib.util
import json
import os
import shutil
import subprocess
import tempfile
import unittest

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WATCH = os.path.join(REPO, "watch", "factory-watch")
FAKES = os.path.join(REPO, "tests", "fakes")
LIMIT_SCREEN = ("● Running the review...\n\n  ⎿  You've hit your weekly limit · resets Dec 18, 2pm (UTC)\n"
                "\n❯ \n")


def write(path, text):
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


def load_module():
    loader = importlib.machinery.SourceFileLoader("factory_watch", WATCH)
    spec = importlib.util.spec_from_loader("factory_watch", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


def term(addr, name=None, engine="claude", state="idle", parent=None, template=None, labels=None, turn=3):
    lb = {"factory.engine": engine, "factory.claude": "opus", "factory.fallback": "opencode-go/kimi-k3.1-pro"} \
        if engine else {}
    lb.update(labels or {})
    return {"address": addr, "name": name, "state": "live", "parent": parent, "template": template,
            "cwd": "/tmp/repo", "argv": ["sh", "-c", "factory-agent opus opencode-go/kimi-k3.1-pro"],
            "labels": lb, "status": {"state": state}, "turn": turn}


class LimitDetection(unittest.TestCase):
    def test_samples(self):
        fw = load_module()
        path = os.path.join(REPO, "watch", "limit-samples.txt")
        with open(path, encoding="utf-8") as f:
            lines = f.read().splitlines()
        for line in lines:
            if not line.strip() or line.startswith("#"):
                continue
            kind, text = line.split("\t", 1)
            text = text.replace("\\n", "\n")
            with self.subTest(text=text[:70]):
                self.assertEqual(bool(fw.limit_line(text)), kind == "LIMIT")

    def test_only_recent_lines_count(self):
        fw = load_module()
        old = "You've hit your limit · resets 3pm (UTC)\n" + "\n".join(f"line {i}" for i in range(60))
        self.assertIsNone(fw.limit_line(old))


class Scenarios(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        os.makedirs(os.path.join(self.dir, "screens"))
        self.env = dict(os.environ, FAKE_DIR=self.dir,
                        FACTORY_HC=os.path.join(FAKES, "hc"),
                        FACTORY_HERDR_TASK=os.path.join(FAKES, "herdr-task"),
                        FACTORY_AGENT_BIN=os.path.join(FAKES, "factory-agent"),
                        FACTORY_WATCH_HOME=os.path.join(self.dir, "state"),
                        FACTORY_WATCH_NOTIFY="0", FACTORY_WATCH_AUTO="1", FACTORY_WATCH_MAX_HANDOVERS="2")
        write(os.path.join(self.dir, "calls.log"), "")

    def tearDown(self):
        shutil.rmtree(self.dir)

    def world(self, terms, screens=None, queue=None):
        write(os.path.join(self.dir, "terms.json"), json.dumps({"terminals": terms}))
        for addr, text in (screens or {}).items():
            write(os.path.join(self.dir, "screens", addr), text)
        write(os.path.join(self.dir, "queue.json"), json.dumps({"liveAgents": queue or []}))

    def watch(self, *args, stdin=None):
        return subprocess.run(["python3", "-I", WATCH, *args], env=self.env, capture_output=True,
                              text=True, input=stdin or "", timeout=60)

    def calls(self, prog=None):
        with open(os.path.join(self.dir, "calls.log")) as f:
            out = [json.loads(l) for l in f if l.strip()]
        return [c for c in out if prog is None or c[0] == prog]

    def mutations(self):
        read_only = {"ls", "get", "read", "events"}
        return [c for c in self.calls() if not (c[0] == "hc" and c[1] in read_only)
                and not (c[0] == "herdr-task" and c[1:3] in (["agent", "list"], ["queue", "status"]))]

    def terms(self):
        with open(os.path.join(self.dir, "terms.json")) as f:
            return json.load(f)["terminals"]

    def test_child_role_is_relaunched_on_go(self):
        self.world([term("t1", "lead", state="working"),
                    term("t2", "review-x", parent="t1", template="factory-review")],
                   {"t2": LIMIT_SCREEN})
        r = self.watch("scan")
        self.assertEqual(r.returncode, 0, r.stderr)
        calls = self.mutations()
        self.assertIn(["factory-agent", "--mark-down", "opus"], calls)
        run = next(c for c in calls if c[:2] == ["hc", "run"])
        self.assertEqual(run[run.index("--name") + 1], "review-x-go")
        self.assertEqual(run[run.index("--parent") + 1], "t1")
        self.assertEqual(run[-2], "factory-review")
        self.assertIn("weekly limit", run[-1])
        self.assertTrue(any(c[:3] == ["hc", "send", "t1"] for c in calls))
        self.assertIn(["hc", "kill", "t2"], calls)

    def test_manual_lead_with_children_is_kept_until_they_finish(self):
        self.world([term("t1", "lead-csv", template="factory-lead", parent="t0"),
                    term("t0", None, engine=None, state="working"),
                    term("t3", "build-csv", engine="go", state="working", parent="t1")],
                   {"t1": LIMIT_SCREEN})
        self.watch("scan")
        calls = self.mutations()
        run = next(c for c in calls if c[:2] == ["hc", "run"])
        self.assertEqual(run[run.index("--name") + 1], "lead-csv-go")
        self.assertIn("build-csv", run[-1])  # told to adopt its child
        self.assertNotIn(["hc", "kill", "t1"], calls)
        self.assertEqual(next(t for t in self.terms() if t["address"] == "t1")["labels"]["factory.superseded"], "1")
        # the child finishes -> the old lead is closed on the next pass
        self.world([t for t in self.terms() if t["address"] != "t3"])
        self.watch("scan")
        self.assertIn(["hc", "kill", "t1"], self.mutations())

    def test_queue_lead_returns_to_queue_and_gets_takeover_note(self):
        q = {"address": "t1", "runId": "run-1", "taskId": "task-1", "taskTitle": "Add CSV export",
             "projectId": json.dumps([None, "/tmp/repo"])}
        self.world([term("t1", None, parent=None), term("t3", "build-csv", engine="go", parent="t1")],
                   {"t1": LIMIT_SCREEN}, [q])
        self.watch("scan")
        calls = self.mutations()
        self.assertIn(["herdr-task", "run", "stop", "--run", "run-1", "--project", "/tmp/repo"], calls)
        self.assertFalse(any(c[:2] == ["hc", "run"] for c in calls))  # the queue relaunches, not us
        self.assertNotIn(["hc", "kill", "t1"], calls)
        # the queue relaunches the task on Go as t5
        terms = self.terms() + [term("t5", None, engine="go", state="working")]
        self.world(terms, queue=[dict(q, address="t5", runId="run-2")])
        self.watch("scan")
        note = next(c for c in self.mutations() if c[:3] == ["hc", "send", "t5"])
        self.assertIn("build-csv", note[3])
        self.assertIn("git diff", note[3])
        # sent once only
        self.watch("scan")
        self.assertEqual(sum(1 for c in self.mutations() if c[:3] == ["hc", "send", "t5"]), 1)

    def test_queue_terminal_found_through_queue_status(self):
        # the tracker doesn't list it as an agent, but its project's active run names it
        self.world([term("t1", None)], {"t1": LIMIT_SCREEN})
        write(os.path.join(self.dir, "queue-status.json"), json.dumps({"exists": True, "activeRuns": [
            {"runId": "run-7", "taskId": "task-7", "taskTitle": "T", "terminal": "t1"}]}))
        self.watch("scan")
        self.assertIn(["herdr-task", "run", "stop", "--run", "run-7", "--project", "/tmp/repo"], self.mutations())
        self.assertIn(["hc", "kill", "t1"], self.mutations())  # no agents of its own: closed now

    def test_queue_auto_mode_relaunches_and_note_names_live_agents(self):
        q = {"address": "t1", "runId": "run-1", "taskId": "task-1", "taskTitle": "T",
             "projectId": json.dumps([None, "/tmp/repo"])}
        kid = term("t3", "rev-go", engine="go", state="idle", parent="t1")
        self.world([term("t1", None), kid], {"t1": LIMIT_SCREEN}, [q])
        write(os.path.join(self.dir, "queue-status.json"), json.dumps(
            {"exists": True, "mode": "auto", "activeRuns": [dict(q, terminal="t1")]}))
        self.watch("scan")
        calls = self.mutations()
        self.assertIn(["herdr-task", "queue", "start", "--project", "/tmp/repo", "--task", "task-1"], calls)
        with open(os.path.join(self.dir, "state", "watch.json")) as f:
            pending = json.load(f)["pending"]
        self.assertEqual(len(pending), 1)
        self.assertNotIn("msg", pending[0])  # references only; rebuilt when sent
        # the queue relaunches as t5 (busy on its first turn); the note is sent
        # right away - hc holds the draft - and names the child alive *then*
        self.world(self.terms() + [term("t5", None, engine="go", state="working", turn=0)],
                   queue=[dict(q, address="t5", runId="run-2")])
        self.watch("scan")
        note = next(c for c in self.mutations() if c[:3] == ["hc", "send", "t5"])
        self.assertIn("rev-go", note[3])

    def at_parallel_limit(self, first=None):
        """Hand over a queue lead whose relaunch is refused (parallel limit by default)."""
        q = {"address": "t1", "runId": "run-1", "taskId": "task-1", "taskTitle": "T",
             "projectId": json.dumps([None, "/tmp/repo"])}
        self.world([term("t1", None)], {"t1": LIMIT_SCREEN}, [q])
        self.queue_mode("auto", [dict(q, terminal="t1")])
        self.start_result(first or {"ok": True, "started": False, "reason": "parallel_limit"})
        self.watch("scan")
        self.assertEqual(self.starts(), 1)
        self.assertEqual(self.pending()[0].get("retry"), "/tmp/repo")
        self.world([])
        self.queue_mode("auto", [])

    def queue_mode(self, mode, runs):
        write(os.path.join(self.dir, "queue-status.json"),
              json.dumps({"ok": True, "exists": True, "mode": mode, "activeRuns": runs}))

    def start_result(self, res):
        write(os.path.join(self.dir, "queue-start.json"), json.dumps(res))

    def starts(self):
        return sum(1 for c in self.calls() if c[:3] == ["herdr-task", "queue", "start"])

    def pending(self):
        with open(os.path.join(self.dir, "state", "watch.json")) as f:
            return json.load(f)["pending"]

    def test_queue_parallel_limit_is_retried_until_started(self):
        self.at_parallel_limit()
        self.watch("scan")  # still full
        self.assertEqual(self.starts(), 2)
        self.assertIn("retry", self.pending()[0])
        self.start_result({"ok": True, "started": True})
        self.watch("scan")
        self.assertEqual(self.starts(), 3)
        self.assertNotIn("retry", self.pending()[0])  # the takeover note is still owed
        self.watch("scan")
        self.assertEqual(self.starts(), 3)

    def test_queue_retry_stops_when_the_user_switches_to_manual(self):
        self.at_parallel_limit()
        self.queue_mode("manual", [])
        self.watch("scan")
        self.assertEqual(self.starts(), 1)
        self.assertNotIn("retry", self.pending()[0])

    def test_queue_retry_stops_when_the_queue_already_took_the_task(self):
        self.at_parallel_limit()
        self.start_result({"ok": False, "error": {"code": "task_not_queued", "message": "running"}})
        self.watch("scan")
        self.assertNotIn("retry", self.pending()[0])
        self.watch("scan")
        self.assertEqual(self.starts(), 2)

    def test_queue_retry_survives_tracker_timeouts(self):
        self.at_parallel_limit()
        self.start_result({"ok": False, "error": {"code": "tracker_timeout", "message": "no response"}})
        for _ in range(4):
            self.watch("scan")
        self.assertEqual(self.starts(), 5)
        self.assertIn("retry", self.pending()[0])

    def test_queue_retry_waits_while_the_tracker_is_unreachable(self):
        self.at_parallel_limit()
        write(os.path.join(self.dir, "queue-status.json"), json.dumps({"ok": False}))
        self.watch("scan")
        self.assertEqual(self.starts(), 1)
        self.assertIn("retry", self.pending()[0])

    def test_failed_launches_are_retried_a_few_times_only(self):
        failed = {"ok": False, "error": {"code": "launch_failed", "message": "no tab"}}
        self.at_parallel_limit(first=failed)  # attempt 1 is the handover itself
        for _ in range(4):
            self.watch("scan")
        self.assertEqual(self.starts(), 3)
        self.assertNotIn("retry", self.pending()[0])
        with open(os.path.join(self.dir, "state", "watch.log")) as f:
            self.assertIn("needs you", f.read())

    def test_launch_in_progress_is_checked_again(self):
        self.at_parallel_limit(first={"ok": True, "started": False, "reason": "already_starting"})
        self.start_result({"ok": False, "error": {"code": "task_not_queued", "message": "running"}})
        self.watch("scan")
        self.assertNotIn("retry", self.pending()[0])

    def test_deleted_task_is_dropped(self):
        self.at_parallel_limit()
        self.start_result({"ok": False, "error": {"code": "unknown_task", "message": "gone"}})
        self.watch("scan")
        self.assertEqual(self.pending(), [])

    def test_old_cli_without_started_and_note_after_a_retry(self):
        self.at_parallel_limit()
        self.start_result({"ok": True})
        self.watch("scan")
        self.assertNotIn("retry", self.pending()[0])
        self.world([term("t5", None, engine="go", state="working", turn=0)],
                   queue=[{"address": "t5", "runId": "run-2", "taskId": "task-1", "taskTitle": "T",
                           "projectId": json.dumps([None, "/tmp/repo"])}])
        self.watch("scan")
        self.assertEqual(sum(1 for c in self.mutations() if c[:3] == ["hc", "send", "t5"]), 1)
        self.assertEqual(self.pending(), [])

    def test_queue_manual_mode_waits_for_start(self):
        q = {"address": "t1", "runId": "run-1", "taskId": "task-1", "taskTitle": "T",
             "projectId": json.dumps([None, "/tmp/repo"])}
        self.world([term("t1", None)], {"t1": LIMIT_SCREEN}, [q])
        write(os.path.join(self.dir, "queue-status.json"), json.dumps(
            {"exists": True, "mode": "manual", "activeRuns": [dict(q, terminal="t1")]}))
        self.watch("scan")
        self.assertFalse(any(c[:3] == ["herdr-task", "queue", "start"] for c in self.mutations()))

    def test_scan_keeps_working_when_the_state_dir_is_unwritable(self):
        import stat
        ro = os.path.join(self.dir, "readonly")
        os.makedirs(ro)
        os.chmod(ro, stat.S_IRUSR | stat.S_IXUSR)  # no write permission
        self.env["FACTORY_WATCH_HOME"] = os.path.join(ro, "state")
        self.world([term("t2", "review-x", template="factory-review")], {"t2": LIMIT_SCREEN})
        r = self.watch("scan")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("state dir unusable", r.stderr)
        calls = self.mutations()
        self.assertTrue(any(c[:2] == ["hc", "run"] for c in calls))  # the handover still happened
        self.assertIn(["hc", "kill", "t2"], calls)
        os.chmod(ro, stat.S_IRWXU)

    def test_leaves_working_unlabelled_and_go_terminals_alone(self):
        self.world([term("t1", "busy", state="working"),
                    term("t2", "mine", engine=None),
                    term("t3", "go-role", engine="go")],
                   {"t1": LIMIT_SCREEN, "t2": LIMIT_SCREEN, "t3": LIMIT_SCREEN})
        self.watch("scan")
        self.assertEqual(self.mutations(), [])

    def test_max_handovers(self):
        self.env["FACTORY_WATCH_MAX_HANDOVERS"] = "1"
        self.world([term("t2", "review-x", template="factory-review")], {"t2": LIMIT_SCREEN})
        self.watch("scan")
        self.world([term("t4", "review-x-go", template="factory-review")], {"t4": LIMIT_SCREEN})
        write(os.path.join(self.dir, "calls.log"), "")
        self.watch("scan")
        calls = self.mutations()
        self.assertFalse(any(c[:2] == ["hc", "run"] for c in calls))
        self.assertIn(["hc", "label", "t4", "factory.notified=1"], calls)

    def test_notify_only_mode(self):
        self.env["FACTORY_WATCH_AUTO"] = "0"
        self.world([term("t2", "review-x", template="factory-review")], {"t2": LIMIT_SCREEN})
        self.watch("scan")
        self.assertEqual(self.mutations(), [["hc", "label", "t2", "factory.notified=1"]])

    def test_superseded_lead_that_resumes_is_interrupted(self):
        kid = term("t3", "build", engine="go", parent="t1")
        self.world([term("t1", "lead", state="working", labels={"factory.superseded": "1"}), kid])
        self.watch("scan")
        self.assertIn(["hc", "interrupt", "t1"], self.mutations())

    def test_fallback_cli(self):
        self.world([term("t2", "review-x", template="factory-review", state="working")])
        # without --yes and without a terminal to confirm in: shows the plan, changes nothing
        r = self.watch("fallback", "review-x")
        self.assertEqual(r.returncode, 3)
        self.assertIn("interrupted", r.stdout)
        self.assertEqual(self.mutations(), [])
        r = self.watch("fallback", "review-x", "--dry-run")
        self.assertEqual(r.returncode, 0)
        self.assertEqual(self.mutations(), [])
        r = self.watch("fallback", "review-x", "--yes")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        calls = self.mutations()
        self.assertIn(["hc", "interrupt", "t2"], calls)
        self.assertTrue(any(c[:2] == ["hc", "run"] for c in calls))
        r = self.watch("fallback", "--undo")
        self.assertIn(["factory-agent", "--mark-up", "opus"], self.mutations())
        r = self.watch("fallback", "nope")
        self.assertEqual(r.returncode, 1)

    def test_fallback_refuses_non_factory_and_go(self):
        self.world([term("t2", "mine", engine=None), term("t3", "go-role", engine="go")])
        self.assertEqual(self.watch("fallback", "mine", "--yes").returncode, 1)
        self.assertEqual(self.watch("fallback", "go-role", "--yes").returncode, 1)
        self.assertEqual(self.mutations(), [])


if __name__ == "__main__":
    unittest.main()
