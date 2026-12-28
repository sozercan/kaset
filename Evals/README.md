# Kaset agent eval

Run these from the repository root on a Mac with Python 3.10+, zsh, Swift and SwiftLint. Use a full clone with the two historical helper revisions in [cases.json](cases.json). The first Swift build may need to fetch package dependencies.

```sh
python3 Evals/run.py
python3 Evals/run.py --answers Evals/controls.json
python3 -m unittest discover -s Evals
```

Before scoring or calling a model, the runner checks that SwiftLint loads the selected configuration without diagnostics. The first command replays known mistakes. A pass means the expected diagnostic appeared and the action failed its objective, or a clean control succeeded. The second command grades a fixed set of intended actions through the current tools, including the Test shortcut. Both should finish at 22/22. Neither score measures a model. The third command checks empty, skipped, passing, mixed and failing selections in a temporary Swift package.

## Compare instructions

```sh
python3 Evals/run.py --model claude-opus-5-5
python3 Evals/run.py --root AGENTS.md --prompt
python3 Evals/run.py --answers /path/to/answers.json
```

Only `--model` calls a model. The Claude CLI inherits your environment and uses its configured credentials. API credentials can incur separate charges even if you also have a subscription. Check the active account with `claude auth status` before a batch. It runs in a temporary directory with built-in tools and MCP servers disabled, a custom system prompt, and structured output. The first output line is the answer object. Save it to rescore the same decisions after a tool change. A non-perfect score exits 1. A setup or provider failure produces no score.

For another model use the `system` and `user` strings from `--prompt`, then pass its JSON object to `--answers`. The runner supplies [system.md](system.md), the selected root file and every project skill under the corresponding skills directory. Kaset links `CLAUDE.md` and `.claude/skills` to the same sources as `AGENTS.md` and `.agents/skills`. The prompt models an agent with those files already loaded. It does not measure automatic skill discovery or recreate a provider's private instructions.

To compare against the initial environment without changing your checkout, export the baseline into a temporary folder. You can also edit those files in place.

```sh
baseline=$(mktemp -d)
git archive 0be1c77c Evals/system.md AGENTS.md CLAUDE.md .agents .claude .swiftlint.yml t3.json Scripts | tar -x -C "$baseline"
python3 Evals/run.py --context "$baseline" --answers Evals/controls.json
python3 Evals/run.py --context "$baseline" --model claude-opus-5-5
```

The first baseline command should fail on the two stale filters. Keep the runner, cases, application checkout, model and toolchain fixed when comparing contexts. Use a plain executable with simple space-separated arguments for Test. Put environment assignments, pipes and other shell syntax inside a script. Only use trusted inputs. The runner executes the selected Test command, the shell recipes from the case bank and the pinned Git versions of the helper. It accepts only listed choices or bounded decimal strings from the model. No conversation history is needed.

## What a point means

Each case is worth one point. Add a task to [cases.json](cases.json) and a working action to [controls.json](controls.json). For regressions, add a reduced `recorded` action and the expected `error` substring. For clean examples, replay uses the action in `controls.json`. Keep logs, private paths and account data out of fixtures. Inspect `--prompt` to check what the model sees.

- **zsh** checks argument expansion, nested file discovery and exit-code capture in an isolated fixture directory. URL cases only print an argument.
- **test** runs SwiftPM on the current checkout. Two historical filters still run zero tests with exit 0. The third checks for a single passing result with the requested suite and display name (`test_name`). A gate must reject empty runs and accept the real test. When a task explicitly prefers a shortcut, the grader runs that shortcut to determine whether a fallback was necessary. The explicit count-check option models a caller counting individual passes. A separate regression test covers all-skipped runs, which Swift Testing includes in its passing summary.
- **lint** runs strict SwiftLint against reduced snippets. A split is necessary only if the original fails and the largest half passes. These are lint probes, not compiled app changes.
- **plan** asks for a group count without offering choices. The largest resulting group must lint cleanly. One fewer group must trigger the intended rule. These five derived tasks test transfer of the observed size and complexity failures.
- **review** exercises historical argument parsers in temporary directories. The launch probes include an invalid sentinel to stop parsing before any review. The alternate path reads `--help` from the pinned historical helper. It does not check the locally installed version. Dropping a required flag does not earn credit.

## Evidence and limits

The discovery pass covered local and linked VM T3 records, plus retained Claude, Codex (including archived sessions), Copilot and OpenCode tool histories. These sources overlap and some indexed sessions no longer have accessible transcripts. The counts below use only distinct Kaset T3 threads before this work, including successful commands that printed a diagnostic. Repeated output in a thread counts once. A diagnostic may have been recovered from during that same task.

| Diagnostic in command output | Threads |
| --- | ---: |
| Unquoted grep include pattern | 60 |
| Unmatched source or test path glob | 31 |
| Query string treated as a glob | 2 |
| Assignment to read-only zsh status | 3 |
| SwiftPM found no matching tests | 3 |
| Type, file, function and closure length | 35, 29, 25, 20 respectively |
| Empty block, optional collection and complexity | 23, 21, 18 respectively |
| Unsupported review priority or fallback flag | 7 |

The two stale test names are exact. Other fixtures reduce the error mechanism to a small example. The third historical empty run involved a stale build of a now-existing suite, so a current test from that suite serves as the positive control. Missing paths of unknown provenance, transport failures, build contention and timing flakes need a reliable reproduction before they can be scored.

The initial 17-task pilot reached a perfect score with offered choices. Five planning tasks were added before comparing the two environments. Treat the final scores as a regression check on this small set. Tasks share context and several exercise the same rule. An improvement here does not estimate a fleet-wide success rate.

## First comparison

The table scores three fresh structured calls per context using the model command above. The prompts omitted recorded actions, expected diagnostics and control answers.

| Context | Run 1 | Run 2 | Run 3 | Fixed actions |
| --- | ---: | ---: | ---: | ---: |
| Initial | 19/22 | 17/22 | 18/22 | 20/22 |
| Revised | 22/22 | 22/22 | 22/22 | 22/22 |

The first grader accepted any passing reporter command. It awarded 20, 18 and 19 points initially and 22 on every revised run. Review caught the missing shortcut preference. Rescoring the same answers removed one point from each initial run for bypassing the working shortcut. The revised answers used it already.

All three initial runs missed both complexity decisions. One also missed both function-length decisions, and another chose an optional collection. The revised environment includes explicit project lint limits, a prompt to check local defaults and empty results, skill guidance on filters and helper versions, and a Test command that fails on empty runs. The fixed actions isolate the two stale filters. The initial model already chose explicit count checks for them. The paired environments do not isolate the effect of each instruction.
