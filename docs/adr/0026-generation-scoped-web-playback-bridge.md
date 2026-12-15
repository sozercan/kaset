# ADR-0026: Generation-Scoped Web Playback Bridge Events

## Status

Accepted. Amended for YouTube Music by the load-token bridge described in
"Amendment: YouTube Music load tokens" below. Regular YouTube later moved to
per-document random tokens (see below), and the generation counter was removed;
`WebPlaybackDocumentGeneration` keeps only the URL, request and response
helpers.

## Context

Kaset's YouTube Music and regular YouTube players both keep one persistent
`WKWebView` and translate JavaScript bridge messages into native playback
state. Full-page navigation is asynchronous: the outgoing document remains
alive while Kaset pauses it and prepares the next watch page.

The outgoing page can therefore publish late state, progress, ended, media-key,
AirPlay, lyrics, or metadata events after native state has already selected the
next item. A video ID alone is not a safe boundary:

- the old and new documents can report different IDs during one explicit load;
- same-document YouTube autoplay/SPA transitions legitimately change IDs and
  must still reach native reconciliation;
- duplicate queue entries can share an ID;
- a replaced WebView can retain a message handler long enough to deliver a late
  callback.

Tests previously exercised `PlayerService` methods directly or inspected script
strings. They did not establish that an active bridge message came from the one
WebView document currently allowed to mutate native state.

## Decision

Every full-page playback navigation receives a monotonically increasing
**document generation** managed by native Swift.

- `WebPlaybackDocumentGeneration` owns committed, pending, provisionally
  loading, and invalidated generations independently of video identity.
- Beginning a navigation reserves a generation and temporarily suppresses
  outgoing-document bridge messages.
- Immediately before `WKWebView.load`, the still-current reserved generation is
  marked provisionally loading. A superseded asynchronous callback cannot start
  an older load.
- The generation becomes committed only from `WKNavigationDelegate.didCommit`.
  If WebKit cancels or fails before commit, the previous committed document is
  not trusted as the requested video: the requested WebView identity is cleared,
  prior bridge generations are invalidated, and playback becomes explicitly
  retryable.
- A superseded request that never reaches `WKWebView.load` drops its reservation.
  Explicit user cancellation is stricter: it pauses the surviving page,
  invalidates every prior generation, clears WebView identity, and leaves the
  selected item as a deferred retry rather than re-authorizing an outgoing page
  that may represent different content.
- Main-frame document navigations not initiated by Kaset are cancelled; the
  playback document itself remains a hidden media surface rather than a general
  browser tab. Fragment-only same-document navigation is left alone. While a
  navigation is reserved, other document-changing page actions are cancelled;
  while it is provisional, only requests associated with that generation may
  cross the expected HTTPS playback origin or an explicit allowlist of
  Google/YouTube consent and authentication origins.
- An allowlisted HTTPS consent or authentication intermediary may commit as the
  current WebKit document and is temporarily revealed so the user can complete
  the interaction. Its generation remains in-flight, so it cannot publish
  playback bridge state; only the expected playback origin activates the
  generation. Tokenless GET continuations are rebound with the generation
  token. A tokenless POST is passed through unchanged only when the committed
  intermediary generation matches, both the current and destination URLs are
  trusted intermediaries, and any `mainDocumentURL` generation is absent or
  matching. This narrow exception preserves form bodies that WebKit omits from
  the navigation-policy request. A server-redirected tokenless GET re-enters
  navigation-action policy and is cancelled and restarted with the generation
  token before response validation. Untrusted origins, captive portals,
  unrelated error pages, and unsupported challenges remain in the
  cancellation/retry path.
- Starting a newer explicit load cancels the previous provisional load before
  replacing the WebView-wide user-script list. Server redirects refresh the
  bootstrap fallback; redirect requests remain associated through the original
  generation-bearing `mainDocumentURL` even when the redirect target drops the
  query item. YouTube's one-shot resume seek is retained on that tracked
  navigation and reinstalled for each redirect hop.
- Internal `about:blank`/`data:` navigations used to blank a torn-down WebView
  are allowed; their origins cannot pass the playback bridge source gate.
- Teardown or WebView replacement invalidates every earlier generation.
- The reserved generation is encoded in a watch URL query item. A stable
  document-start bootstrap reads that navigation-bound token into
  `window.__kasetDocumentGeneration`; this avoids assigning a later token to an
  earlier provisional document through the WebView-wide user-script list.
- Every playback bridge payload includes the document generation.
- Coordinators accept a payload only when both conditions hold:
  1. It comes from the expected HTTPS YouTube main-frame origin.
  2. `message.webView` is the current singleton playback WebView.
  3. The payload generation is the active native generation and no newer
     navigation is pending.
- A WebContent-process termination invalidates the terminated document and
  starts one fresh generation-scoped navigation. Music reuses restored-session
  reconciliation to preserve seek/play intent, using the last non-ad content
  clock when an ad is active; terminal music states are not resurrected, and a
  fresh `.loading` selection never inherits the previous track's clock. YouTube
  reloads playing content at its content position and defers a paused reload
  until explicit resume.
- Music restoration ignores placeholder/no-media and ad clock samples. Its
  autoplay intent is re-synchronized at document commit and remains retryable
  across asynchronous `play()` rejection, so pause/stop intent cannot be
  overwritten by a late `canplay` callback.
- Navigation records live through `didFinish`/`didFail`, not merely `didCommit`,
  so a post-commit failure invalidates the failed document. Terminal cancellation
  (including committed-but-still-loading navigation) or failure clears the
  requested WebView identity and leaves playback in an explicit retry state
  rather than re-authorizing the outgoing page.

The gate deliberately does **not** require the observed video ID to match the
requested video ID. Same-document drift remains visible to existing queue and
YouTube SPA reconciliation.

### Amendment: regular YouTube watch bridge

The regular YouTube watch WebView no longer reserves and commits generations in
a shared counter. Each explicit load creates one `YouTubeWatchDocument` value
holding a random 53-bit token, the requested video, a navigation stage
(`requested`, `intermediary`, `validated`, `committed`, `finished`) and any
one-shot resume seek. Replacing or discarding that value is the invalidation.
The coordinator compares the token in bridge payloads with the current
document by value, and accepts messages only after its own watch response is
validated and committed, from the main frame of `https://www.youtube.com` on
the delegate's own WebView. The navigation-chain, intermediary, rebinding and
response-validation rules above are unchanged and still use the shared
`WebPlaybackDocumentGeneration` helpers.

Native playback state is one phase enum (`idle`, `loading`, `live`,
`deferred`) plus one intent enum (`play`, `stalled`, `resume`, `pause`).
Activity, conclusion and media-occurrence tokens are gone. The loading timeout
and related-video lookups are owned `Task`s that are cancelled rather than
fenced by generations. Remote commands are admitted by an event-time intent
clock. Recovery seeks are owned by the observer script: it binds the target to
the reported video, retries at most three times, guards against snap-back, and
posts a single `SEEK_RESULT` with the document token.

## Consequences

- Late events from an outgoing or replaced document cannot overwrite a newer
  explicit playback intent.
- The same mechanism applies consistently to music state/ended/lyrics/AirPlay/
  audio-quality/media-key events and YouTube state/ended events.
- Core generation transitions, URL trust checks, bridge acceptance, retry plans,
  and script payload contracts have deterministic unit coverage. WebKit delegate
  sequencing is still verified through focused packaged runtime probes because
  `WKNavigation` instances cannot be constructed in a pure unit test.
- This decision does not yet separate requested/in-flight/committed video IDs,
  automatically retry ordinary navigation failures, or unify every near-end and
  ended signal into one native transition. Those reliability improvements build
  on this document boundary in later increments. Per-element duplicate/stale
  ended callbacks are rejected at the script boundary in this increment.
- Any new script that posts to a playback message handler must include the
  document generation or its messages will be rejected by design.

## Amendment: YouTube Music load tokens

The YouTube Music player replaced document generations with a per-load token,
which keeps the same guarantee with less state.

- Every explicit music load creates a `MusicWebLoad` with a fresh random token,
  the requested video, its start position, and whether playback is wanted.
  `PlayerService.binding` (`idle`, `deferred`, `loading`, `loaded`) is the only
  record of which load the page is allowed to report for.
- The token reaches the page as `window.__kasetLoad = {token, playing}` through
  the document-start bootstrap for full loads, or through the router script for
  in-page navigation. Every state and ended message carries it.
- `SingletonPlayerWebView` accepts a message only from its current WebView's
  main frame on `https://music.youtube.com`. `MusicWebSync` then ignores state
  and ended events whose token is not the current load's token. A load is
  confirmed only when a matching state reports the requested video with ready
  media.
- Main-frame navigations that Kaset did not start are cancelled, except
  fragment-only changes. While Kaset's own navigation is in progress, the music
  origin and the trusted consent and sign-in intermediaries are allowed.
- Navigation failure, teardown, and content-process termination are handled by
  moving the binding (to `deferred` for retry, or by reloading at the last
  content position), not by tracking navigation objects.

Late events from an outgoing document carry the previous token and are
dropped. Same-document drift to a different video under the current token still
reaches native reconciliation.
