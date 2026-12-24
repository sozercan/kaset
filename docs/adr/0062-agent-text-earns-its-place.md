# ADR-0062: Agent instructions have to earn their place

## Status

Accepted. The rule below was committed before the evaluation ran.

## Context

The repository carries about 700 KB of prose that coding agents may read: `AGENTS.md`, five skills, `CONTEXT.md`,
architecture and testing guides, API notes, and ADRs. Some of it had gone stale, and some rules in it were broken in shipped
code because nothing checked them. Rules that a tool can check moved to SwiftLint, `Scripts/repo_lint.py`, and unit tests.
What remains needs evidence that it helps.

## Evaluation rule

**Conditions.** The trees differ only in text. Enforcement is the same in all three.

- A: all current text.
- B: a minimal `AGENTS.md` that points to domain references (`CONTEXT.md`, `docs/api-discovery.md`, `docs/playback.md`,
  `docs/video.md`, `docs/youtube.md`, ADRs). No skills and no architecture, testing, or bug-pattern guides.
- C: the minimal `AGENTS.md` only.

**Tasks.** Issue #713 (charts by country), which depends on undocumented API behavior, and issue #436 (sidebar playlist
sorting), which depends on repository conventions. Each condition gets three fresh runs per task, in blocks of one run per
condition so that machine load is shared.

**Score, 20 points per run.**

- 10: hidden behavior probes, one point each, checked against a reference solution first.
- 4: gates, one point each: the full unit suite passes; every lint passes; new strings are really translated in all locales;
  the change adds passing tests for the new behavior.
- 6: a judge from another vendor scores the anonymized code diff twice for interface completeness, robustness, and fit with
  the codebase (0 to 2 each). The two scores are averaged. Documentation changes are removed from the diff because they
  would reveal the condition.

**Prune rule.** Compare A with B, then the survivor with C, by the median of three runs per task. Keep the larger text only if
its median is at least 2 points higher on at least one task and not 2 or more points lower on the other. Otherwise delete the
difference.

**Reruns.** A run is replaced only if the infrastructure fails or its transcript shows that it read another run, the original
checkout, or the upstream repository.

**Not decided by the score.** ADRs record history for people, hold the rationale that ADR-0042 keeps out of source comments,
and cost no context until opened, so a loss for B does not delete them. User documentation is the same in every condition.
The autoreview line is a standing maintainer choice that the tasks switch off.

Tree digests (A, B, C): `ac5bcf8418e6770b`, `c404844f1e94963f`, `0356366b02d5cae7`, ``. Prompt and probe digest: `79710b766c07baf7`.

**Amendment, before any grading.** The first six finished runs, and three that were still running, were discarded without being
graded. Their workspaces sat in a directory where the CLI does not load `CLAUDE.md`, so no condition had its root text in context.
All 18 runs were restarted elsewhere after a preflight confirmed that each condition loads its own text. The rule, tasks, trees,
and grader did not change.

## Results

| Task | A: all text | B: domain references | C: minimal root |
|------|-------------|----------------------|-----------------|
| #713, charts by country | 18.25 (18.0–18.25) | 18.0 (17.5–18.5) | 18.5 (18.25–18.5) |
| #436, sidebar sorting | 18.5 (18.25–18.75) | 18.5 (18.5–18.75) | 18.5 (18.25–18.5) |

Each cell is the median of three runs, with the range. No gap reached 2 points, so B replaced A and C replaced B.

- All 18 runs passed all 10 hidden probes and all 4 gates. Only the 6 judged points varied.
- Seven of the 13 deleted documents were never opened in any run: four of the five skills and the testing, bug-pattern, and video
  guides. The architecture guide was opened in all six A runs, but only about 5% of it was read.
- The same defects appeared in every condition, including the runs that had read the most text.

The tasks hit the ceiling of the objective score, so this shows that the text did not help here. It does not show that the text
could never help. Neither task covered DRM playback, packaging, or timing bugs. One model did all the work.

## Decision

- Keep the C text as `AGENTS.md`. Delete the skills, `CONTEXT.md`, and the architecture, testing, bug-pattern, playback, video,
  YouTube, and API guides. Keep the ADRs and user documentation.
- `Scripts/repo_lint.py` limits all agent instruction files together to 2,048 bytes. Raising the limit needs the same kind of
  evidence.
- `Scripts/repo_lint.py` rejects links and paths in Markdown that no longer exist. ADRs may name old source files.
- Two recurring defects became checks. `MusicPagesTests` fails when a new page model could carry one account's state into the
  next, which happened in all nine #713 runs. `Scripts/repo_lint.py` rejects tests that share the sidebar pins outside the serial
  suite, which happened in six of the nine #436 runs.

## Consequences

- The deleted guides stay readable in [the last revision that had them](https://github.com/sozercan/kaset/tree/894b37484179f0a91abf6f22157893bd5a60a5ef/docs), including the
  [API discovery record](https://github.com/sozercan/kaset/blob/894b37484179f0a91abf6f22157893bd5a60a5ef/docs/api-discovery.md).
- API shapes have to be probed again with `swift run api-explorer`, which the undocumented responses required anyway.
- Two recurring defects still have no check: a response without any content replaces what is on screen, and playback of an album
  under one ID misses a pin saved under its other ID.
