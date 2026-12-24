# ADR-0062: Agent instructions have to earn their place

## Status

Proposed. The rule below was committed before the evaluation ran.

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
