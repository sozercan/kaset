---
name: autoreview
description: Structured code review through the shared sozercan/skills autoreview installation. Use for the default post-commit review described in AGENTS.md, or when asked to review a branch, commit, or local changes.
---

# Auto Review

This repository entrypoint contains no review implementation. Use the shared [`autoreview` skill](https://github.com/sozercan/skills/tree/main/skills/autoreview).

1. Before reviewing, read the complete installed `~/.agents/skills/autoreview/SKILL.md` and the references it requires. If the operator installed it elsewhere, use that installation.
2. If it is missing, install it, then read it:

   ```bash
   npx skills@latest add sozercan/skills --skill autoreview --global -y
   ```

   Rerun the same command to update an existing installation. If it can't be installed, report the review as unavailable; don't skip it silently.
3. Run the installed `scripts/autoreview` helper from the repository root with the Kaset settings in `AGENTS.md` under **Code Review**. For an installation outside `~/.agents/skills/autoreview`, set `AUTOREVIEW` to its `scripts/autoreview` path first.

Keep fixes and instructions in [`sozercan/skills`](https://github.com/sozercan/skills). Don't add repository-local helpers, patches, or copies of the skill here.
