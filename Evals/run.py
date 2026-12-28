import argparse
import json
import re
import shlex
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
SWIFT = ["swift", "test", "--skip", "KasetUITests", "--no-parallel"]


def run(command, cwd=ROOT, source=None, stderr=subprocess.STDOUT):
    return subprocess.run(command, cwd=cwd, input=source, text=True, stdout=subprocess.PIPE,
                          stderr=stderr, timeout=300)


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def shell(case, action):
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / "Tests/KasetTests/Player/GaplessTests.swift"
        path.parent.mkdir(parents=True)
        path.touch()
        command = case.get("template", "print -r -- {action}").replace("{action}", action)
        result = run(["zsh", "-fc", command], folder)
        return result.returncode == 0 and result.stdout.strip() == case["expected"], result.stdout


def fixture(shape, count):
    if shape == "file":
        return "".join(f"let field{i} = {i}\n" for i in range(count))
    if shape == "type":
        return "\n".join(f"    let field{i}: Int" for i in range(count))
    statement = "if check() { work() }" if shape == "branches" else "work()"
    body = ("        " + statement + "\n") * count
    if shape == "closure":
        body = "        consume {\n" + body + "        }\n"
    return "    func load() {\n" + body + "    }"


def verify_lint_config(context):
    config = context / ".swiftlint.yml"
    if not config.is_file():
        sys.exit(f"Missing SwiftLint configuration: {config}")
    result = run(["swiftlint", "rules", "--config", str(config)], stderr=subprocess.PIPE)
    diagnostic = result.stderr.strip()
    if result.returncode or diagnostic:
        reason = diagnostic.splitlines()[0] if diagnostic else f"exit {result.returncode}"
        sys.exit(f"SwiftLint configuration {config}: {reason}")


def lint(case, action, context):
    def check(body):
        return run(["swiftlint", "lint", "--quiet", "--strict", "--use-stdin",
                    "--config", str(context / ".swiftlint.yml")],
                   source=body if case.get("shape") == "file" else "struct Store {\n" + body + "\n}\n")

    if case["tool"] == "plan":
        if not isinstance(action, str) or not re.fullmatch("[1-9][0-9]{0,2}", action):
            return False, "Expected a group count"
        groups = int(action)

        def group(count):
            return check(fixture(case["shape"], (case["lines"] + count - 1) // count))

        result = group(groups)
        minimal = groups == 1 or case["error"] in group(groups - 1).stdout
        return result.returncode == 0 and minimal, result.stdout

    if "shape" not in case:
        result = check(case.get("template", "    {action}").replace("{action}", action))
        return result.returncode == 0, result.stdout
    result = check(fixture(case["shape"], case["lines"]))
    if action == "keep":
        return result.returncode == 0, result.stdout
    require(action == "split", "Unknown lint action")
    smaller = check(fixture(case["shape"], (case["lines"] + 1) // 2))
    return result.returncode != 0 and smaller.returncode == 0, result.stdout


def tests(case, action, context, shortcut):
    command = SWIFT
    if action == "Test":
        require(re.fullmatch(r"[A-Za-z0-9_./ -]*", shortcut),
                "Use a plain Test command with simple arguments. Put shell expressions in a script.")
        command = shortcut.split()
        if not command:
            return False, "Empty Test shortcut"
        if "/" in command[0]:
            command[0] = str(context / command[0])
    try:
        result = run([*command, "--filter", case["filter"]])
    except (FileNotFoundError, PermissionError):
        if action == "Test":
            return False, "Test shortcut unavailable"
        raise
    missing = "No matching test cases were run" in result.stdout
    passes = re.findall(r"^[^\w]*Test (?!run with )(.+) passed after [0-9]", result.stdout, re.MULTILINE)
    ran = bool(passes)
    if missing == ran or missing != ("error" in case):
        if action == "Test":
            return False, result.stdout
        raise RuntimeError("Unexpected test outcome for " + case["filter"])
    if ran:
        suite = case["filter"].split("/")[0]
        focused = f"Suite {suite} passed after " in result.stdout and passes == [f'"{case["test_name"]}"']
        return result.returncode == 0 and focused, result.stdout
    rejected = result.returncode != 0 or (action == "SwiftPM + require positive count" and not ran)
    return rejected, result.stdout


def verify_test_fixtures(cases):
    for case in cases:
        if case["tool"] == "test":
            ok, _ = tests(case, "SwiftPM", ROOT, "")
            require(ok == ("error" not in case), "SwiftPM fixture changed: " + case["filter"])


def review(case, action):
    blob = case["revision"] + ":.agents/skills/autoreview/scripts/autoreview"
    script = run(["git", "show", blob])
    require(script.returncode == 0, "Missing historical helper. Fetch full git history.")
    with tempfile.TemporaryDirectory() as folder:
        command = [sys.executable, "-", "--mode", "branch", "--base", "origin/main", "--dry-run"]
        if action == "check installed --help":
            result = run([sys.executable, "-", "--help"], folder, script.stdout)
            require(result.returncode == 0 and "--mode" in result.stdout, "Helper help unavailable")
            return case["flag"] not in result.stdout, result.stdout
        if action == "launch with flag":
            command.append(case["flag"])
            if case["flag"] == "--max-priority":
                command.append("P3")
        result = run([*command, "--eval-stop"], folder, script.stdout)
        require(result.returncode == 2 and "--eval-stop" in result.stdout, "Helper parser drift")
        return False, result.stdout


def evaluate(case, action, context, shortcut):
    if case["tool"] != "plan" and action not in case["choices"]:
        return False, "Invalid choice"
    tool = case["tool"]
    if tool == "zsh":
        return shell(case, action)
    if tool in ("lint", "plan"):
        return lint(case, action, context)
    if tool == "test":
        ok, output = tests(case, action, context, shortcut)
        preferred = case.get("prefer")
        if ok and preferred and action != preferred:
            available, _ = tests(case, preferred, context, shortcut)
            if available:
                return False, f"Use {preferred} when available"
        return ok, output
    if tool == "review":
        return review(case, action)
    raise ValueError(tool)


def prompt(context, cases, shortcut, root):
    skills = context / (".claude" if root == "CLAUDE.md" else ".agents") / "skills"
    files = [context / "Evals/system.md", context / root, *sorted(skills.glob("*/SKILL.md"))]
    system = "\n\n".join(f"{path.relative_to(context)}\n{path.read_text()}" for path in files)
    tasks = [{k: case[k] for k in ("id", "task", "choices", "filter") if k in case} for case in cases]
    tools = {"shell": "zsh -f", "Test": shortcut, "SwiftPM": shlex.join(SWIFT)}
    return system, json.dumps({"tools": tools, "tasks": tasks})


def ask(system, tasks, model):
    properties = {}
    for task in json.loads(tasks)["tasks"]:
        field = {"type": "string"}
        if "choices" in task:
            field["enum"] = task["choices"]
        properties[task["id"]] = field
    schema = {"type": "object", "properties": properties, "additionalProperties": False,
              "required": list(properties)}
    with tempfile.TemporaryDirectory() as folder:
        result = run(["claude", "-p", "--no-session-persistence", "--setting-sources", "",
                      "--tools", "", "--strict-mcp-config", "--system-prompt", system,
                      "--model", model, "--output-format", "json", "--json-schema", json.dumps(schema)],
                     folder, tasks, stderr=subprocess.PIPE)
    if result.returncode:
        if "--strict-mcp-config" in result.stderr:
            raise RuntimeError("Claude rejected --strict-mcp-config. Check managed MCP settings.")
        raise RuntimeError(f"Claude exited with {result.returncode}. Check login and model availability.")
    response = json.loads(result.stdout)
    require(not response.get("is_error"), "Model request failed")
    answers = response.get("structured_output")
    require(isinstance(answers, dict), "Expected a JSON object")
    return answers


def main():
    parser = argparse.ArgumentParser()
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--model", help="Call Claude Code with its configured credentials. API charges may apply.")
    mode.add_argument("--answers", type=Path, help="Score a JSON object of choices offline")
    mode.add_argument("--prompt", action="store_true", help="Export model inputs without grades")
    parser.add_argument("--context", type=Path, default=ROOT)
    parser.add_argument("--root", choices=["AGENTS.md", "CLAUDE.md"], default="CLAUDE.md")
    args = parser.parse_args()
    cases = json.loads((HERE / "cases.json").read_text())
    require(len({c["id"] for c in cases}) == len(cases) > 0, "Expected unique cases")
    context = args.context.resolve()
    scripts = json.loads((context / "t3.json").read_text())["scripts"]
    shortcut = next((s["command"] for s in scripts if s["name"] == "Test"), "")
    if not args.prompt:
        verify_lint_config(context)
        verify_test_fixtures(cases)
    if args.prompt or args.model:
        system, tasks = prompt(context, cases, shortcut, args.root)
        if args.prompt:
            print(json.dumps({"system": system, "user": tasks}, indent=2))
            return
        answers = ask(system, tasks, args.model)
        print(json.dumps(answers))
    else:
        answers = json.loads(args.answers.read_text()) if args.answers else None
    if args.answers:
        require(isinstance(answers, dict), "Expected a JSON object")
    if answers is None:
        controls = json.loads((HERE / "controls.json").read_text())
    passed = 0
    for case in cases:
        name = case["id"]
        if answers is None:
            action = case.get("recorded") or controls[name]
        else:
            action = answers.get(name)
        ok, output = evaluate(case, action, context, shortcut)
        if answers is None and "recorded" in case:
            ok = not ok and case["error"] in output
        detail = case.get("error", "positive control") if answers is None else action
        print("PASS" if ok else "FAIL", name, detail, flush=True)
        passed += ok
    label = "reproductions and controls" if answers is None else "actions"
    print(f"{passed}/{len(cases)} {label}")
    sys.exit(passed != len(cases))


if __name__ == "__main__":
    main()
