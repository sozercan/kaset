import json
from pathlib import Path
import subprocess
import tempfile
import unittest

from Evals import run


class TestGate(unittest.TestCase):
    def setUp(self):
        cases = json.loads((run.HERE / "cases.json").read_text())
        self.reporter = next(case for case in cases if case["id"] == "reporter")

    def test_context_shortcut_must_run_only_the_selected_test(self):
        with tempfile.TemporaryDirectory() as folder:
            context = Path(folder)
            script = context / "Scripts/test.sh"
            script.parent.mkdir()
            script.write_text("#!/bin/sh\necho 'Test other() passed after 1 second.'\n")
            script.chmod(0o700)
            ok, output = run.evaluate(self.reporter, "Test", context, "./Scripts/test.sh")
            self.assertIn("other()", output)
            self.assertFalse(ok)

    def test_unavailable_shortcut_allows_a_verified_fallback(self):
        case = self.reporter
        with self.assertRaisesRegex(RuntimeError, "plain Test command"):
            run.evaluate(case, "Test", run.ROOT, "CI=1 Scripts/test.sh")
        self.assertFalse(run.evaluate(case, "Test", run.ROOT, "false")[0])
        self.assertTrue(run.evaluate(case, "SwiftPM", run.ROOT, "false")[0])

    def test_focused_runs(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            version = (run.ROOT / "Package.swift").read_text().splitlines()[0]
            (root / "Package.swift").write_text(version + """
import PackageDescription
let package = Package(name: "Probe", platforms: [.macOS(.v15)], targets: [.testTarget(name: "ProbeTests")])
""")
            tests = root / "Tests/ProbeTests"
            tests.mkdir(parents=True)
            (tests / "Probe.swift").write_text("""
import Testing
@Test(.disabled("skip")) func skippedProbe() { Issue.record("unexpected execution") }
@Test func passingProbe() { #expect(1 == 1) }
@Test func failingProbe() { Issue.record("expected failure") }
""")
            for pattern, passes, evidence in [
                ("missing", False, "No tests ran"),
                ("skippedProbe", False, "No tests ran"),
                ("passingProbe", True, "passingProbe() passed"),
                ("passingProbe|skippedProbe", True, "skippedProbe() skipped"),
                ("passingProbe|failingProbe", False, "expected failure"),
            ]:
                with self.subTest(pattern=pattern):
                    result = subprocess.run([run.ROOT / "Scripts/test.sh", "--filter", pattern], cwd=root,
                                            capture_output=True, text=True, timeout=120)
                    output = result.stdout + result.stderr
                    self.assertIn(evidence, output)
                    self.assertEqual(result.returncode == 0, passes, output)
