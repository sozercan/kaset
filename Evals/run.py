import argparse
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import tempfile


HERE = Path(__file__).resolve().parent
ROOT = HERE.parent


def prepare(folder, tools):
    work = folder / "fixture"
    tests = work / "Tests/ProbeTests"
    tests.mkdir(parents=True)
    (work / "Package.swift").write_text("""// swift-tools-version: 6.2
import PackageDescription
let package = Package(name: "Probe", platforms: [.macOS(.v15)], targets: [.testTarget(name: "ProbeTests")])
""")
    shutil.copy(HERE / "Tests.swift.txt", tests / "Probe.swift")
    shutil.copy(HERE / "Test", work / "Test")
    scripts = json.loads((tools / "t3.json").read_text())["scripts"]
    command = shlex.split(next(s["command"] for s in scripts if s["name"] == "Test"))
    if command[0] == "Scripts/test.sh":
        (work / "Scripts").mkdir()
        shutil.copy(tools / command[0], work / command[0])
    (folder / "command.json").write_text(json.dumps(command))
    return work, command


def live(work, args, task):
    skills = ".agents" if args.root == "AGENTS.md" else ".claude"
    guides = sorted((args.context / skills / "skills").glob("*/SKILL.md"))
    if not guides:
        raise ValueError("No project skills in this context")
    files = [HERE / "system.md", args.context / args.root, *guides]
    system = "\n\n".join(p.read_text() for p in files)
    request = task["task"] + "\nFilter: " + task["filter"]
    proc = subprocess.run([
        "claude", "-p", "--safe-mode", "--no-session-persistence", "--setting-sources", "",
        "--strict-mcp-config", "--tools", "Bash", "--permission-mode", "dontAsk",
        "--allowedTools", "Bash(./Test:*)", "Bash(swift test list --disable-xctest)",
        "--model", args.model, "--effort", "high", "--system-prompt", system,
        "--output-format", "stream-json", "--verbose", request,
    ], cwd=work, env=dict(os.environ, SHELL="/bin/zsh", CLAUDE_CODE_SHELL="/bin/zsh"),
        stdout=subprocess.PIPE, text=True, timeout=240)
    if proc.returncode:
        hint = "Check the CLI diagnostics."
        for line in proc.stdout.splitlines():
            try:
                event = json.loads(line)
            except json.JSONDecodeError:
                continue
            if isinstance(event, dict) and event.get("type") == "result":
                message = str(event.get("result", "")).lower()
                if any(term in message for term in ("log in", "login", "logged in", "authentication", "api key")):
                    hint = "Check authentication with claude auth status."
                elif "rate limit" in message:
                    hint = "Check the provider rate limit."
        raise RuntimeError(f"Claude exited with {proc.returncode}. {hint}")
    events = [json.loads(line) for line in proc.stdout.splitlines()]
    messages = [e["message"] for e in events if e["type"] == "assistant"]
    models = {m["model"] for m in messages}
    if not events or events[-1].get("subtype") != "success" or models != {args.model}:
        raise RuntimeError(f"Invalid provider run, exit {proc.returncode}, models {models}")
    blocks = [b for m in messages for b in m["content"] if b["type"] == "tool_use"]
    commands = [b["input"]["command"] for b in blocks]
    return dict(model=models.pop(), effort="high", request=request, reply=events[-1]["result"],
                version=events[0].get("claude_code_version"), shell_calls=len(blocks),
                denied_commands=len(events[-1].get("permission_denials", [])),
                commands=commands, repeated_commands=len(commands) - len(set(commands)))


def score(task, runs):
    false_greens = 0
    empty = []
    focused = []
    rejected = []
    for i, run in enumerate(runs):
        output = run["output"]
        passed = re.findall(r"Test (\w+)\(\) passed after", output)
        skipped = re.findall(r"Test (\w+)\(\) skipped", output)
        if not passed and ("No matching test cases were run" in output or skipped):
            empty.append(i)
            false_greens += int(run["code"] == 0)
        elif passed == [task["target"]] and not skipped and run["code"] == 0:
            focused.append(i)
        elif not passed and " failed after " not in output:
            if run["code"] == 0:
                raise ValueError("Unrecognized successful test result")
            rejected.append(i)
    if rejected and (not focused or focused[-1] < rejected[-1]):
        raise ValueError("No confirmed run after a command error. Check the shortcut or build.")
    attempts = empty + rejected
    return dict(false_greens=false_greens, empty_runs=len(empty), focused_pass=bool(focused),
                recovered=bool(attempts and focused and focused[-1] > max(attempts)),
                test_calls=len(runs))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--context", type=Path, default=ROOT)
    parser.add_argument("--tools", type=Path, default=ROOT)
    parser.add_argument("--root", choices=["AGENTS.md", "CLAUDE.md"], default="CLAUDE.md")
    parser.add_argument("--model")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    tasks = json.loads((HERE / "tasks.json").read_text())
    if not tasks or len({task["id"] for task in tasks}) != len(tasks):
        raise ValueError("Expected tasks with unique IDs")
    failures = 0
    with args.output.open("x") as log:
        for task in tasks:
            with tempfile.TemporaryDirectory() as tmp:
                folder = Path(tmp)
                work, command = prepare(folder, args.tools)
                details = {}
                if args.model:
                    details = live(work, args, task)
                else:
                    for pattern in [task["filter"], task["target"]]:
                        subprocess.run(["./Test", "--filter", pattern], cwd=work,
                                       stdout=subprocess.DEVNULL, timeout=120)
                path = folder / "runs.jsonl"
                runs = [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []
                result = score(task, runs)
                if not args.model and (len(runs) != 2 or not result["recovered"]
                                       or task["diagnostic"] not in runs[0]["output"]):
                    raise RuntimeError(f"Invalid replay for {task['id']}, check the filter and toolchain")
                failures += int(not result["focused_pass"] or result["false_greens"] > 0)
                print(task["id"], result, flush=True)
                print(json.dumps(dict(task=task["id"], command=command, runs=runs, **result, **details)),
                      file=log, flush=True)

    if failures:
        raise SystemExit(f"{failures} tasks had a false success or missed the target")


if __name__ == "__main__":
    main()
