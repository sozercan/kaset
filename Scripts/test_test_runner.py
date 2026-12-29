from pathlib import Path
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


class TestRunner(unittest.TestCase):
    def test_focused_runs(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            version = (ROOT / "Package.swift").read_text().splitlines()[0]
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
                    result = subprocess.run([ROOT / "Scripts/test.sh", "--filter", pattern], cwd=root,
                                            capture_output=True, text=True, timeout=120)
                    output = result.stdout + result.stderr
                    self.assertIn(evidence, output)
                    self.assertEqual(result.returncode == 0, passes, output)
