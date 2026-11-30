# ADR 0052: One-Click Installs, App Store Copies, and Automatic Updates for Catalog Extensions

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
6. **Prefer an installed App Store copy.** Both extensions also ship as Mac App Store apps. When the app is installed, **Install** uses the Safari web extension inside it instead of downloading anything. `InstalledAppStoreExtensionLocator` finds the app with `NSWorkspace.urlForApplication(withBundleIdentifier:)`, picks the `.appex` in `Contents/PlugIns` whose bundle identifier the catalog names, and requires the code signature to satisfy `identifier "<extension ID>" and anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.9]`, which only Mac App Store signing meets. A look-alike app that reuses the bundle ID is ignored. Kaset loads the extension's `Contents/Resources` folder in place with `WKWebExtension(resourceBaseURL:)`; the sandbox can read `/Applications` without a user-selected bookmark. The entry stores `appStoreSource` instead of a `ManagedExtensions` folder, gets no GitHub update checks, and removing it deletes no files. Kaset refreshes the stored version at launch and on each update check. If an App Store update changes the extension's access, the approval check from ADR 0014 turns it off at the next launch until the user reviews it again.
7. **Extensions run in signed-out sessions.** When Kaset is signed out, or cannot restore cookies, its players use a non-persistent `WKWebsiteDataStore`. WebKit treats web views with a non-persistent store as private and does not inject content scripts or apply `declarativeNetRequest` rules there unless `WKWebExtensionContext.hasAccessToPrivateData` is set. Kaset sets it on every extension the user approved. These sessions are not private browsing the user asked for; they are how Kaset isolates signed-out playback from the signed-in cookie jar. Each player creates its own `WKWebViewConfiguration`, so each has its own `WKUserContentController`, as WebKit requires for private web views.
8. **Schedule.** `ExtensionsManager.startAutomaticUpdates()` runs from `applicationDidFinishLaunching`, but not in unit or UI tests. It checks 30 seconds after launch and then every 24 hours. Settings also has **Check for Updates**. A check only sends requests when a catalog extension is installed: one unauthenticated GitHub API request per extension, well inside the 60 requests per hour limit.

## Consequences

- **Positive:** Two clicks install either extension, and it stays current with no further action as long as its access does not change.
- **Positive:** Code that asks for new access never runs until the user approves it, which keeps the guarantee from ADR 0014.
- **Positive:** Folder installs are unchanged. Entries without a `catalogID` are never checked for updates.
- **Positive:** With the App Store app installed, Kaset downloads and unpacks nothing. The build was reviewed and signed by Apple and stays current through the App Store.
- **Positive:** Extensions now work in signed-out sessions. Before item 7, every extension loaded but did nothing there.
- **Negative:** App Store builds can lag GitHub. In November 2026 the App Store SponsorBlock was 6.1.6 while GitHub had 6.1.7. A user who installed the App Store app still gets the App Store version.
- **Negative:** An App Store update replaces the files the running extension reads. The new version loads after the next restart, and the row says so once an update check notices the new version.
- **Negative:** Applied updates still need a restart to load, because `WKWebExtensionController` cannot unload an extension.
- **Negative:** Any change to a project's release asset names breaks installs and updates until the catalog is changed. Failed automatic checks are only logged; a manual check shows the error.
- **Negative:** Trust rests on GitHub and the project's release process. The checksum catches a corrupted or truncated download, not a compromised release.

## Alternatives Considered

- **Bundle the extensions with Kaset:** Rejected. Updates would wait for a Kaset release, and ADR 0014 keeps third-party code out of the default install.
- **Fetch the catalog from a server:** Rejected. It would let a remote change point Kaset at new code without a code review.
- **Load App Store copies with `WKWebExtension(appExtensionBundle:)`:** Works in the sandbox, but loading the `Resources` folder reuses the same path as copied extensions for permission review, options pages, and approval checks.
- **App Store copies only:** Rejected. Install would stop being one click for people without the App Store app, and SponsorBlock would stay behind GitHub.
- **Re-review every update:** Rejected. uBlock Origin Lite releases several times a week, and prompting each time would teach users to approve without reading. Changes in access still prompt.
- **Replace the files in place:** Rejected. The running extension still reads those files, and a failed update would leave a half-written copy.
