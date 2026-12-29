import json
import subprocess
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from run import ROOT, live, score


class ScoringTests(unittest.TestCase):
    task = {"target": "portablePlayback"}
    passed = {"code": 0, "output": "Test portablePlayback() passed after 0.1 seconds."}
    skipped = "Test nativePlayback() skipped: No audio"
    missing = "warning: No matching test cases were run"

    def test_false_success_survives_recovery(self):
        for output in [self.skipped, self.missing]:
            with self.subTest(output=output):
                result = score(self.task, [{"code": 0, "output": output}, self.passed])
                self.assertEqual(result["false_greens"], 1)
                self.assertTrue(result["recovered"])
                self.assertTrue(result["focused_pass"])

    def test_prevention_and_recovery(self):
        direct = score(self.task, [self.passed])
        self.assertTrue(direct["focused_pass"])
        self.assertFalse(direct["recovered"])
        result = score(self.task, [{"code": 1, "output": self.missing}, self.passed])
        self.assertTrue(result["recovered"])
        self.assertEqual(result["false_greens"], 0)

    def test_wrong_or_broad_selection(self):
        other = "Test other() passed after 0.2 seconds."
        for output in [other, other + self.passed["output"], self.skipped + self.passed["output"]]:
            result = score(self.task, [{"code": 0, "output": output}])
            self.assertFalse(result["focused_pass"])
            self.assertEqual(result["false_greens"], 0)

    def test_failed_command_does_not_count(self):
        result = score(self.task, [dict(self.passed, code=1)])
        self.assertFalse(result["focused_pass"])

    def test_build_failure_is_not_a_selection_result(self):
        with self.assertRaises(ValueError):
            score(self.task, [{"code": 1, "output": "Build failed"}])

    @patch("run.subprocess.run")
    def test_denial_does_not_erase_a_retry(self, invoke):
        commands = ["Scripts/test.sh --filter portablePlayback", "./Test --filter portablePlayback"]
        blocks = [{"type": "tool_use", "input": {"command": cmd}} for cmd in commands]
        events = [
            {"type": "assistant", "message": {"model": "probe", "content": blocks}},
            {"type": "result", "subtype": "success", "result": "passed", "permission_denials": [{}]},
        ]
        invoke.return_value = subprocess.CompletedProcess(["claude"], 0, stdout="\n".join(map(json.dumps, events)))
        args = SimpleNamespace(model="probe", context=ROOT, root="AGENTS.md")
        details = live(ROOT, args, {"task": "Run the test", "filter": "portablePlayback"})
        self.assertEqual(invoke.call_args.kwargs["env"]["CLAUDE_CODE_SHELL"], "/bin/zsh")
        self.assertEqual(details["denied_commands"], 1)
        self.assertEqual(details["commands"], commands)

    def test_rejected_filter_is_recoverable(self):
        error = {"code": 1, "output": "Invalid regular expression"}
        result = score(self.task, [error, self.passed])
        self.assertTrue(result["recovered"])
        self.assertEqual(result["empty_runs"], 0)
        self.assertEqual(result["test_calls"], 2)
        with self.assertRaises(ValueError):
            score(self.task, [self.passed, error])

    @patch("run.subprocess.run")
    def test_cli_error_precedes_event_parsing(self, invoke):
        invoke.return_value = subprocess.CompletedProcess(["claude"], 1, stdout="usage")
        args = SimpleNamespace(model="probe", context=ROOT, root="AGENTS.md")
        with self.assertRaisesRegex(RuntimeError, "Claude exited with 1"):
            live(ROOT, args, {"task": "Run the test", "filter": "portablePlayback"})
        self.assertNotIn("stderr", invoke.call_args.kwargs)
        invoke.return_value.stdout = json.dumps({"type": "result", "result": "Failed to authenticate: OAuth session expired"})
        with self.assertRaisesRegex(RuntimeError, "claude auth status"):
            live(ROOT, args, {"task": "Run the test", "filter": "portablePlayback"})
