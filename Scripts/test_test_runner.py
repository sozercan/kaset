import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


class TestRunner(unittest.TestCase):
    def test_shortcut_uses_checked_runner(self):
        scripts = json.loads((ROOT / "t3.json").read_text())["scripts"]
        self.assertEqual([s["command"] for s in scripts if s["name"] == "Test"], ["Scripts/test.sh"])

    def test_failed_verification_stops_packaging(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            scripts = root / "Scripts"
            scripts.mkdir()
            entry = scripts / "compile_and_run.sh"
            entry.write_bytes((ROOT / "Scripts/compile_and_run.sh").read_bytes())
            for tool in ("dirname", "cut", "mkdir", "rm", "cat"):
                (root / tool).symlink_to(shutil.which(tool, path="/usr/bin:/bin"))
            for name, command in {
                "shasum": "echo 12345678",
                "pgrep": "exit 1",
                "pkill": "exit 0",
                "test.sh": "echo tested >> trace; exit 1",
                "build-app.sh": "echo packaged >> trace",
                "open": "echo launched >> trace",
            }.items():
                path = (scripts if name.endswith(".sh") else root) / name
                path.write_text("#!/bin/bash\n" + command + "\n")
                path.chmod(0o755)
            result = subprocess.run(["/bin/bash", entry, "--test"], cwd=root, text=True, capture_output=True,
                                    env={"PATH": folder, "TMPDIR": folder}, timeout=10)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("swift test failed", result.stderr)
            self.assertEqual((root / "trace").read_text().splitlines(), ["tested"])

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
