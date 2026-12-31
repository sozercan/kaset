# ADR-0035: Gapless Playback via YouTube Music Native Queue

## Status

Accepted. The implementation was restructured as described in "Amendment:
playback engine rewrite" below; the queue-injection strategy is unchanged.

## Context

Kaset plays YouTube Music through a singleton hidden `WKWebView` because DRM-protected
YouTube Music audio cannot be played through `AVPlayer`. Before this change, queue
advancement usually meant navigating the WebView to a new `watch` URL for every
track. That approach had two user-visible problems:

- a full page navigation could leave several seconds of silence between tracks;
- YouTube Music autoplay could briefly win the race and start an unrelated track
  before Kaset corrected back to its local queue.

Users reported this as both a gapless-playback feature request and a playback bug:
queued next tracks did not reliably start when the current track ended or when the
user pressed Next.

A native audio engine is not available for YouTube Music, so the realistic goal is
not sample-perfect gapless playback. The goal is to avoid unnecessary WebView page
reloads and let YouTube Music's own player perform the transition whenever Kaset
can safely keep YouTube Music's native queue aligned with Kaset's queue.

## Decision

Kaset keeps its local queue as the source of truth, but mirrors the next expected
track into YouTube Music's native **Up Next** queue ahead of time.

- `SingletonPlayerWebView` eagerly preloads the YouTube Music app shell after login,
  and mounts on demand when signed-out public playback creates a pending video, so
  subsequent loads can prefer in-page router navigation over full page loads.
- `loadVideo(videoId:)` first tries YouTube Music's internal SPA router with a
  `watchEndpoint`; it falls back to a full `watch` URL only when the router is not
  available or rejects the command.
- `PlayerService+WebQueueSync` calls `syncWebQueue()` only when playback is in a
  stable state (`.playing` or `.paused`) and no main-document navigation is in
  progress. A navigation completion retries synchronization when playback had
  already started before `WKNavigationDelegate.didFinish`.
- `SingletonPlayerWebView+QueueInjection` opens the current player-bar menu,
  positively identifies **Play next**, temporarily replaces its native
  `queueAddEndpoint` target, invokes the menu item's own click path, and restores the
  endpoint immediately afterward. The script waits briefly for the player-bar action
  menu to mount after SPA navigation instead of treating the first missing DOM node
  as a permanent injection failure.
- Before dispatch, the menu endpoint's source video ID must still match Kaset's
  current queue song. The page preserves rendered queue-row occurrences, accepts an already aligned queue without clicking again, otherwise requires a
  post-click queue change, and reports success only when the expected target becomes
  the row immediately after the rendered selected source row. If that current row is
  absent, stale, duplicated, malformed, or otherwise unconfirmed, the attempt fails closed.
- Swift tracks queue injection as two separate states:
  - `pendingWebQueueInjectionVideoId`: an injection attempt has started but the
    WebView has not confirmed it;
  - `injectedWebQueueVideoId`: the WebView confirmed that the source-bound **Play
    next** click inserted the currently expected next track.
- `handleTrackEnded(observedVideoId:)` starts a bounded native handoff only when
  the readback-confirmed injected video ID still matches the expected next entry.
  The outgoing song remains visible until the media-bound observer reports that
  exact target. A wrong video or the normal three-second timeout falls back through
  `play(song:)` / `loadVideo(videoId:)`. While an advertisement is active, only that
  timeout receives a 15-second stall grace. Advancing ad media refreshes that grace,
  so a healthy ad can finish even when it exceeds 18 seconds. A frozen ad clock or
  stale ad flag still expires; invalid queue relationships bypass the grace.
- Document-scoped playback events carry an observer epoch and media generation.
  Kaset consumes each ended media occurrence once, rejects duplicate/older events,
  and advances the occurrence generation for a same-element replay without
  prematurely rebinding media identity.
- Playback progress and duration come from the media element associated with the
  reported identity; the player-bar DOM is used only as a fallback when media
  timing is unavailable.
- Track end waits for native queue maintenance only when no successor is currently
  materialized. Generation-scoped waiters resume on completion, invalidation, or
  successor insertion. External queue replacements cancel stale maintenance,
  while task-local ownership lets maintenance apply its own mix/Smart Shuffle
  queue mutations without self-canceling.
- Radio-queue enrichment preserves the active queue-entry UUID so replacing API
  metadata does not look like a new playback occurrence to the media-generation guard.
- A queue edit during a pending native handoff revalidates source/target UUID
  adjacency. If adjacency changes, Kaset deterministically loads the newly expected
  next entry rather than the stale target.
- Main-document completion/failure callbacks are matched to the latest `WKNavigation`
  and current `WKWebView` before they clear the injection gate.
- Any deterministic navigation, queue replacement, empty queue persistence, or stale
  result clears both Swift-side and page-side queue-injection state.
- Web queue synchronization follows the live queue even when the persistence
  signature is unchanged, which is required for ephemeral Smart Shuffle entries.
- Hidden preload and restored-session pages start with autoplay blocked. Explicit
  user actions such as Resume/Next/Previous unblock autoplay.

## Consequences

### Positive

- Queue transitions can be handled by YouTube Music's own player without reloading
  the whole WebView page for every track.
- Manual Next/Previous stay aligned with Kaset's queue through deterministic
  navigation, while natural track-end handling uses native web-player transitions
  only after both queue readback and actual media identity are confirmed.
- Duplicate tracks, stale `ended` events, failed injection attempts, queue edits,
  repeat modes, and mix/smart-shuffle continuation boundaries have explicit guard
  paths and regression tests.
- If native injection fails or becomes stale, playback correctness wins over
  gaplessness: Kaset performs a deterministic load instead of trusting the web
  queue blindly.

### Negative / Risks

- The queue-injection path depends on YouTube Music DOM structure and command
  payload shape, especially the player-bar menu and **Play next** command.
- The implementation uses YouTube Music's internal `queueAddEndpoint`, menu-click,
  and queue-renderer contracts, which are more fragile than a public API would be.
- Command dispatch no longer rewrites arbitrary YouTube Music JSON payloads.
- Real-world gaplessness still depends on YouTube Music buffering, WebKit timing,
  network state, and YouTube's internal player behavior.
- The code must carefully cancel stale page-side injection attempts when Swift
  state changes, because same-document SPA navigation keeps JavaScript globals
  alive.

## Validation

The implementation adds/updates regression coverage in:

- `PlayerServiceWebQueueSyncTests`
- `PlayerServiceWebQueueSyncFollowUpTests`
- `PlaybackObserverIdentityTests`
- `QueueInjectionScriptTests`
- `PlayerServiceQueueTests`
- `AutoplayRecoveryTests`
- `PlayerServiceLibraryTests`

The covered cases include queue readback confirmation, stale injection results,
duplicate video IDs, navigation races, native handoff confirmation/wrong-track/timeout
fallbacks, active queue-entry identity preservation, empty/edited queues, manual
Next/Previous, repeat modes, restored playback seeks, autoplay blocking, and
account-scoped like/dislike completion races.

## Amendment: playback engine rewrite

The music engine was split into one type per responsibility. The gapless design
above still applies, with these changes to how it is built:

- `MusicWebSync` owns injection state as one enum (`none`, `pending` with an
  attempt count, `confirmed`, `failed`) instead of separate pending and injected
  video IDs. Injection is synchronized after a load is confirmed and after every
  queue change. A "queue source not ready" result is retried every two seconds,
  up to five attempts.
- On a token-matched track end, Kaset hands off to YouTube Music only when the
  confirmed injected video is still the expected next entry. The handoff waits
  up to three seconds, and keeps waiting while ad progress keeps advancing
  (15-second stall grace). When the page reports the injected video under the
  current token, the native queue adopts that entry without a reload; a timeout
  or an unexpected video falls back to a deterministic load.
- Loads try the YouTube Music router first and fall back to a full watch-page
  load if the router is unavailable or the load is not confirmed in time.
  The fallback waits while an ad is still progressing.
- The page observer binds the playing media to a video ID and source URL, so
  `TRACK_ENDED` reports the video that actually played, even after YouTube
  Music has advanced its own player data. Music `TRACK_ENDED` is not posted
  while an ad is showing.
- Document-scoped observer epochs, media generations, and retried ended
  signals were removed; the load token (ADR-0026) plus bound media identity
  replace them.
- Regression coverage moved to tests of the public seams: `MusicWebSyncTests`,
  `MusicTransportTests`, `MusicQueueEditorTests`, `MusicQueueLoaderTests`,
  `PlaybackQueueTests`, and `MusicScriptTests`. A `FakeMusicWebPlayer` stands in
  for the WebView behind the `MusicWebPlaying` protocol.
