---
name: autoreview
description: Structured code review through the shared sozercan/skills installation.
---

# Auto Review

## Contract

- Use canonical [autoreview skill](https://github.com/sozercan/skills/tree/main/skills/autoreview).
- Before reviewing: read complete installed `~/.agents/skills/autoreview/SKILL.md`
  + required references. Another operator-selected location: use that installation.
- Repository entrypoint contains no review implementation.

- Skill missing: clone `https://github.com/sozercan/skills`, or `git pull` an
  existing checkout (older checkouts lack `scripts/install-skills`);
  run `python3 scripts/install-skills autoreview` from checkout.
- Installed link present but `SKILL.md` missing (moved or deleted checkout):
  rerun with `--force` to replace that link; the installer otherwise skips it.
- Windows: use `python`. Symlinks unavailable: `--mode copy` available.
- Can't install: report the review as unavailable; don't skip it silently.

- On an unfamiliar installation, check the installed helper's `--help` before relying on a flag. If a required option is absent, update the shared installation or report the mismatch. Preserve the requested scope and engine constraints.
- Run shared `scripts/autoreview` helper with Python 3 from reviewed repository;
  preserve working directory. Follow repository review requirements + canonical skill.
- Kaset review requirements: the command and settings in `AGENTS.md` under
  **Code Review**. Installation outside `~/.agents/skills/autoreview`: set
  `AUTOREVIEW` to its `scripts/autoreview` path first.
- Codex CLI unavailable: follow the canonical skill's Copilot subagent route,
  preferring an accessible Codex model or a comparable model. Preserve repository
  scope and severity requirements; disclose host/model and limitations. This is
  not a helper engine and does not provide helper isolation or validated status.

- Keep shared fixes/instructions upstream in `sozercan/skills`.
- Update shared checkout once for all symlinked consumers; reinstall copy-mode
  skills after source update. Never add repository-local helpers or test copies.
