# ADR-0056: Open album and artist links

## Status

Accepted

## Context

`URLHandler` parses `kaset://album`, `kaset://artist`, and the matching `music.youtube.com` links
(directly or wrapped in `kaset://open`), but Kaset only logged them and did nothing. Other apps,
scripts, and Shortcuts could start a song in Kaset but couldn't show an album or artist.

Most of Kaset's integrations come from outside the app, built on its scripting surfaces: a Raycast
extension on the AppleScript dictionary ([#41](https://github.com/sozercan/kaset/issues/41)),
scripts and launchers ([#55](https://github.com/sozercan/kaset/issues/55),
[#484](https://github.com/sozercan/kaset/issues/484)), the Open in Kaset browser extension
([#596](https://github.com/sozercan/kaset/issues/596)), and the request in
[#199](https://github.com/sozercan/kaset/issues/199) for Kaset to fit into the wider macOS
ecosystem. Those surfaces could start playback but couldn't show anything, so a tool that found an
album or artist had to send people to the browser. A link is the cheapest surface to adopt, because
anything that can open a URL can use it without Kaset-specific code, and each existing integration
gains a way to show a page without Kaset shipping UI for it.

A script that reads what Kaset is playing had only names to work with: `get player info` and
`get play queue` reported the artist and album as text, with no IDs to build a link from.

Each music tab, and each pinned sidebar item, owns its own `NavigationStack` path, and only the
selected tab's view exists. When a link arrives, the main window may be closed, Kaset may
be showing YouTube, or the selected tab may be one without a stack, such as a tab that needs
sign-in.

Before a URL reached `AppDelegate.application(_:open:)`, SwiftUI's own handler for the `GetURL`
Apple Event (`AppWindowsController.open`, then `activateWindowForExternalEvent`) closed the main
window. `KasetApp.showMainWindow()` reopened it, so every link, even one Kaset ignores, played the
window's close and open animations: the window blinked and grew back. The
`handlesExternalEvents` modifiers that claim links for the existing window didn't prevent it, and
neither did removing them.

`URLHandler` also labels any unrecognized `music.youtube.com/browse/…` page as an album, so a link
to a page such as `FEmusic_home` would reach the album route.

## Decision

- `AppDelegate` installs its own handler for the `GetURL` Apple Event (`kInternetEventClass`,
  `kAEGetURL`) in `applicationWillFinishLaunching`, replacing AppKit's, and feeds the URL into the
  existing delivery queue. SwiftUI's scene routing never sees a link, so nothing closes or reopens
  the window. `open location` from AppleScript, `open`, and `NSWorkspace.open` all send this event.
- Album, artist, and playlist links don't show the main window or activate Kaset. The page is
  pushed whether or not the window is visible, and its size, position, visibility, and miniaturized
  state stay as they were. Song and YouTube video links still show the window, because they start
  playback the user expects to see.
- The page opens on the current music tab's stack, the same way following an album or artist link
  inside Kaset does, so Back returns to where the user was. Kaset switches to Home only when nothing
  that can push the page is showing: no tab is selected, or the selected tab needs sign-in.
- `KasetApp` turns the link into a `MusicNavigationDestination` and passes it to
  `MainWindowModel.open(_:)`. That switches to the YouTube Music source, closes the full-screen
  player, falls back to Home if needed, and stores a `MusicNavigationRequest` (a UUID and the
  destination) in the model's `MusicNavigationRequests`, which `MainWindow` puts in the environment.
- `.playerBarMusicNavigation(path:)`, which every music tab and pinned item already applies to its
  stack, observes the request with `onChange(initial: true)`, consumes it, and appends the
  destination to its path. Observing with `initial` lets a stack that appears after the link
  arrived, such as after a source switch or when the window opens, still take it. Each tab applies
  the modifier several times, so a request is consumed once by UUID, and a newer request
  supersedes an older one.
- The request lives with `MainWindowModel`, which owns the music route, rather than on a playback
  type (ADR-0055). The modifier reads `MusicNavigationRequests` as an optional environment value, so
  a view outside the main window, such as a preview, ignores it instead of crashing.
- Only album IDs starting with `MPRE` or `OLAK` and artist IDs starting with `UC` or `MPLAUC` open a
  page. Kaset ignores anything else.
- A playlist link with an `OLAK` ID opens the album page too, because YouTube Music's Share
  button gives albums as `music.youtube.com/playlist?list=OLAK5uy_…`.
- A page opened from a link knows only its ID, so album and artist pages take their navigation
  title from the loaded detail.
- AppleScript gets no new command. `tell application "Kaset" to open location "kaset://…"` already
  delivers the link to Kaset, including `https://music.youtube.com` links that a browser would
  otherwise handle.
- `get player info` and `get play queue` report `artistId` and `albumId` for each track: the
  channel ID of the first credited artist that has one, and the album's browse ID. They are new
  keys in the existing JSON rather than a new command, so current scripts keep working, and each is
  an empty string when Kaset doesn't have it.

## Consequences

- Anything that can open a URL can show an album or artist page in Kaset, including Shortcuts,
  AppleScript, and the command line.
- Unless a link has to fall back to Home, it doesn't change the selected tab. A user on Charts
  stays on Charts, with the page pushed on top.
- A request waits until a stack takes it. If no music stack appears before the next link, the
  newer request replaces it.
- Links follow App Mode like other music links: with App Mode set to YouTube Only, album and artist
  links are ignored rather than switching sources.
- Other playlist links are still parsed but ignored. Supporting them means adding a destination case,
  because a playlist opens through the same `Playlist` route as an album.
- The Open in Kaset browser extension (ADR-0054) still sends only videos. Sending album and channel
  pages needs changes to the extension's URL patterns, not to Kaset.
- A sender that activates Kaset still brings it forward, and Kaset's activation handling restores a
  closed or minimized main window. `NSWorkspace.OpenConfiguration` activates by default, so a sender
  that should leave Kaset where it is sets `activates = false` (or uses `open -g`).
- Other scene-level external events, such as user activities, still go through SwiftUI's routing
  and the `handlesExternalEvents` modifiers.
- A script can open the current track's artist or album page by passing the IDs from
  `get player info` to these links. Tracks started by video ID and radio tracks carry no album, and
  some tracks in an album's queue carry no artist ID, so scripts have to handle empty IDs.
