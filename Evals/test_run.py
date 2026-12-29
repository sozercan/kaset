import unittest

from run import score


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
