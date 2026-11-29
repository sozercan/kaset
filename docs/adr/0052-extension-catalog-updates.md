# ADR 0052: One-Click Installs and Automatic Updates for Catalog Extensions

**Date:** 2026-11-29
**Status:** Accepted

## Context

[ADR 0014](0014-extensions.md) made extensions user-managed: the user picks an unpacked folder and Kaset copies it. The two extensions people ask for most, uBlock Origin Lite and SponsorBlock, both publish a Safari build on every GitHub release. Installing them meant downloading the zip, unpacking it, finding the folder with `manifest.json`, and repeating that for every release ([#580](https://github.com/sozercan/kaset/issues/580)). uBlock Origin Lite releases several times a week.

## Decision

1. **A fixed, in-code catalog.** `ExtensionCatalog` lists each supported extension with its GitHub repository and a rule for picking its Safari asset (`*.safari.zip` for uBlock Origin Lite, `SafariExtension.zip` for SponsorBlock). Adding an entry is a code change and goes through review. Kaset never downloads extensions from a list fetched at runtime.
2. **Official GitHub releases only.** `GitHubExtensionReleaseClient` reads the 10 most recent releases and takes the newest one that is not a draft or prerelease and has a matching asset. Some uBlock Origin Lite releases have no Safari build, so the newest release is not always the right one. The asset URL must be `https://github.com/…`. When GitHub publishes a `sha256:` digest for the asset, the download must match it. Archives are unpacked with `/usr/bin/ditto`, which keeps the project free of a zip dependency. `manifest.json` may be at the archive root or in a single top-level folder.
3. **Same consent model as folder installs.** A catalog install is added disabled, and the user reviews its access before turning it on, exactly as in ADR 0014. `ManagedExtension` gains `catalogID` and `version` (the release tag). The display name comes from the catalog, because both manifests use `__MSG_` placeholders.
4. **Updates never touch the running copy.** WebKit reads extension resources from disk while the extension runs, so an update is copied into a new `ManagedExtensions/<uuid>` folder and the entry is switched to it. The extension ID, which is also `WKWebExtensionContext.uniqueIdentifier`, stays the same, so extension storage and settings carry over. At launch, `ExtensionsManager` deletes `ManagedExtensions` folders that no entry references. It skips this when `extensions.json` fails to decode, so an unreadable list cannot wipe installed extensions.
5. **Updates that change access need review.** If the new version's `ExtensionPermissions` equal the approved ones, or the extension was never approved, the update is applied straight away and takes effect on the next launch. If an enabled extension's access changes, the update is held in `pendingUpdate`. The current version keeps loading, the row offers **Review Version …**, and Kaset posts one notification. Approving the review swaps the update in. A disabled extension takes the update right away and loses its stale approval, so turning it back on asks for a review.
6. **Schedule.** `ExtensionsManager.startAutomaticUpdates()` runs from `applicationDidFinishLaunching`, but not in unit or UI tests. It checks 30 seconds after launch and then every 24 hours. Settings also has **Check for Updates**. A check only sends requests when a catalog extension is installed: one unauthenticated GitHub API request per extension, well inside the 60 requests per hour limit.

## Consequences

- **Positive:** Two clicks install either extension, and it stays current with no further action as long as its access does not change.
- **Positive:** Code that asks for new access never runs until the user approves it, which keeps the guarantee from ADR 0014.
- **Positive:** Folder installs are unchanged. Entries without a `catalogID` are never checked for updates.
- **Negative:** Applied updates still need a restart to load, because `WKWebExtensionController` cannot unload an extension.
- **Negative:** Any change to a project's release asset names breaks installs and updates until the catalog is changed. Failed automatic checks are only logged; a manual check shows the error.
- **Negative:** Trust rests on GitHub and the project's release process. The checksum catches a corrupted or truncated download, not a compromised release.

## Alternatives Considered

- **Bundle the extensions with Kaset:** Rejected. Updates would wait for a Kaset release, and ADR 0014 keeps third-party code out of the default install.
- **Fetch the catalog from a server:** Rejected. It would let a remote change point Kaset at new code without a code review.
- **Re-review every update:** Rejected. uBlock Origin Lite releases several times a week, and prompting each time would teach users to approve without reading. Changes in access still prompt.
- **Replace the files in place:** Rejected. The running extension still reads those files, and a failed update would leave a half-written copy.
