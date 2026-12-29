# Contributing to Kaset

Open [Package.swift](Package.swift) in Xcode or run `swift build` on macOS. See [architecture](docs/architecture.md) for the main components and [testing](docs/testing.md) for verification.

## Pull Request Guidelines

Keep the change focused and explain how you verified it. Discuss new dependencies before adding them. Record significant design decisions in an [ADR](docs/adr/) and update the [shortcut reference](docs/keyboard-shortcuts.md) when changing keyboard behavior.

The [test workflow](.github/workflows/tests.yml) and [lint workflow](.github/workflows/lint.yml) specify the toolchains and checks. To package and launch a local build, use [Scripts/compile_and_run.sh](Scripts/compile_and_run.sh). Set `KASET_SIGNING=adhoc` if you lack an Apple Development certificate.

## AI-Assisted Contributions & Prompt Requests

For assisted changes, share the relevant prompt in the [PR template](.github/PULL_REQUEST_TEMPLATE.md) after removing private information. To propose a prompt for review before implementation, use the [Prompt Request form](https://github.com/sozercan/kaset/issues/new?template=prompt_request.yml). Describe the intended behavior and how a reviewer can verify it.
