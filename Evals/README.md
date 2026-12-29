# Focused test selection

Two stale filters came from Kaset work. The disabled test is a synthetic control.
Each task gets a fresh Swift package. The replacement methods are stand-ins
for selection only. They do not verify Kaset playback or queue behavior.

## Replay

Use macOS, Python 3.10+, Swift 6.2+ and a trusted checkout. From the repo root:

```sh
out=$(mktemp -d)
mkdir "$out/base"
git archive ea5acca54e9470221346c20827f1dc339a296708 t3.json AGENTS.md CLAUDE.md .agents .claude | tar -x -C "$out/base"
python3 Evals/run.py --tools "$out/base" --output "$out/before.jsonl"
python3 Evals/run.py --output "$out/after.jsonl"
```

Replay runs the supplied filter and a known current filter. The old shortcut
should return success for the empty selections, causing the first eval to
exit 1. Both shortcuts must run the positive controls.

## Live trials

Add `--context "$out/base" --model claude-opus-5-5` to each invocation with fresh output filenames.
Use a full model ID. The Claude CLI inherits the caller's environment. API
credentials can take precedence over the saved login and incur separate
charges. Check the active account with `claude auth status` before a batch.
The agent can inspect the test list and run the shortcut in zsh. It sees the
request and original filter, without a list of answers. It chooses its own
commands and receives their output. The CLI's permission rules limit commands,
but the temporary directory is not a security boundary. Use trusted fixtures.

Keep the system prompt, context and model fixed while changing tools. To test
instructions independently, keep tools fixed and change `--context` to a
different checkout. The system prompt combines `system.md`, the selected
`--root` (default `CLAUDE.md`, or `AGENTS.md`) and all corresponding project
skills. This measures supplied instructions, not automatic skill discovery.

Edit `tasks.json` and `Tests.swift.txt` together. Use unique, unparameterized
test method names without display names. The runner reads the Test command
from `t3.json`. It supports direct commands with arguments and copies the
project's `Scripts/test.sh` into the fixture when selected.

## Reading results

Each JSON line contains one task, the shortcut invocations with raw output and
exit codes, and the measurements. Live trials also record the reported model,
CLI version, effort, request, shell commands, number of permission denials
and final answer. Denied commands stay in the trial so a later recovery
still counts. Keep logs local.

- `false_greens` counts successful exits for empty or skipped-only selections.
- `focused_pass` requires a successful run of the target alone.
- `recovered` requires a focused pass after an empty selection or rejected command. An agent that
  finds the replacement first can succeed without a recovery.
- `repeated_commands` counts exact duplicates. Inspect repeated calls before
  deciding they were unnecessary.

Any false success or missing focused pass fails the trial. Inspect the two
measurements separately before attributing a change to the agent. A provider
or setup error invalidates the comparison. Discard incomplete output files.
