# YouTube Music Playback System

Kaset plays eligible music through AVFoundation by default. See
[ADR-0058](adr/0058-experimental-native-audio.md) for AAC selection, gapless
playback, crossfade and automatic fallback. Open **Playback Details** during
playback to see the selected bitrate or why Kaset switched to WebKit.

## WebKit playback

Kaset uses WebKit for video, podcasts, the equalizer and tracks that cannot
play natively. AirPlay works with both players
([ADR-0062](adr/0062-native-airplay.md)). A single WebView keeps the YouTube Music app shell alive.
When possible, Kaset uses the in-page router and **Up Next** queue to avoid
full page reloads between tracks. The sections below describe this WebKit path.

Regular YouTube video playback uses a separate `YouTubePlayerService` and
`YouTubeWatchWebView`. See [YouTube Mode](youtube.md).

## Architecture

### Components

| Component | File | Purpose |
|-----------|------|---------|
| `SingletonPlayerWebView` | `SingletonPlayerWebView.swift` | Owns the one-and-only WebView, router navigation, and the bridge |
| `PersistentPlayerView` | `PersistentPlayerView.swift` | SwiftUI wrapper for the WebView |
| `MusicPageScript`, `MusicObserverScript`, `MusicMediaSessionScript`, `MusicRouterScript`, `MusicQueueInjectionScript`, `MusicVideoModeScript` | `Services/WebKit/` | Injected page scripts |
| `PlayerService` | `PlayerService.swift` | Observable playback state and the public playback API |
| `MusicTransport` | `MusicTransport.swift` | Play, pause, seek, next/previous, track end, and loads |
| `MusicWebSync` | `MusicWebSync.swift` | Applies bridge events by load token, native handoff, and Play Next injection for YouTube Music's Up Next queue |
| `PlaybackQueue` | `PlaybackQueue.swift` | Value-type queue with entry identity and the pre-shuffle order |
| `AppDelegate` | `AppDelegate.swift` | Window lifecycle for background audio |

### Singleton Pattern

```swift
@MainActor
final class SingletonPlayerWebView {
    static let shared = SingletonPlayerWebView()

    private(set) var webView: WKWebView?
    var currentVideoId: String?

    func getWebView(webKitManager:, playerService:) -> WKWebView
    func loadVideo(videoId: String)
}
```

**Why Singleton?**
- Prevents multiple audio streams
- Survives SwiftUI view recreation
- Survives window close/reopen
- Single source of truth for playback

## Playback Flow

### 1. User Initiates Play

```swift
// In a view
playerService.play(videoId: "dQw4w9WgXcQ")
```

This sets:
- `pendingPlayVideoId` = video ID
- `showMiniPlayer` = `true` (shows toast for user interaction)

### 2. WebView Preloads

`MainWindow` keeps a hidden `PersistentPlayerView` mounted whenever the user is
logged in, even before a track is requested. Signed-out users mount the same view
on demand when public/guest playback creates a pending video. Mounting waits while
restored playback is deferred, and the hidden view yields ownership to the video
window while it is open. The hidden view creates the singleton WebView and preloads
the YouTube Music home page so the app shell and router are ready for playback.

```swift
if MainWindow.shouldMountPersistentPlayer(
    isLoggedIn: authService.state.isLoggedIn,
    pendingVideoId: playerService.pendingPlayVideoId,
    isPendingRestoredLoadDeferred: playerService.isPendingRestoredLoadDeferred,
    showVideo: playerService.showVideo
) {
    PersistentPlayerView(videoId: playerService.pendingPlayVideoId, isExpanded: false)
        .frame(width: 1, height: 1)
        .opacity(0)
}
```

Startup preload blocks autoplay unless the user explicitly starts playback. This
prevents YouTube Music from resuming hidden server-side playback in the 1×1
WebView.

### 3. Video Starts

`PersistentPlayerView` either:

- creates the singleton WebView and preloads the home page;
- reuses the existing WebView;
- asks `SingletonPlayerWebView.loadVideo(videoId:)` to navigate when a pending
  video should autoload.

`loadVideo(videoId:)` prefers same-document router navigation:

```swift
app.resolveCommand({ watchEndpoint: { videoId } })
```

If the router is unavailable, stale, or rejects the command, Kaset falls back to
loading `https://music.youtube.com/watch?v=<videoId>`. An existing playback
document uses `window.location.replace` to keep navigation history bounded;
initial loads use `WKWebView.load`. The router callback is bound to the current
load generation so an older failed router attempt cannot full-load a stale track
over a newer request.

### 4. State Updates

The observer script continuously reports:
- Playback state (`isPlaying`, `progress`, `duration`)
- Track metadata (`title`, `artist`, `thumbnailUrl`)
- The logical player `videoId` plus the media-bound `mediaVideoId`
- `observerEpoch` and `mediaGeneration`, which identify one concrete media occurrence
- Whether the observer thinks the track changed
- The media element's `playbackRate`
- Sanitized audio-quality diagnostics via `PLAYBACK_AUDIO_QUALITY_STATS`

Progress and duration come from the `<video>` element so they remain bound to the
reported media identity; the player-bar progress DOM is only a fallback. Swift
ignores any `STATE_UPDATE` whose load token is not the current load's token before
applying it to `PlayerService`. `MusicWebSync` then decides whether the track
matches Kaset's queue or whether YouTube autoplay needs to be corrected.

Like status and video availability are not read from the page. Swift takes them
from the current track's API metadata and fetches it from the `next` endpoint when
a track starts without feedback tokens, a known like status, or video metadata. Synced-lyrics highlighting extrapolates
from accepted `STATE_UPDATE` samples in `SyncedLyricsTimeline` instead of polling
the page. See [ADR-0056](adr/0056-native-playback-signals.md).

Both playback WebViews share `PlaybackAdDetectionScript`. It checks
`getPresentingPlayerType(true) === 2` on the movie player and Music's `playerApi`,
with `ad-showing` and `ad-interrupting` player classes as fallbacks. The argument
includes server-stitched ad segments when the player exposes them. Player ad
events and class mutations report transitions even while playback is paused.
API hookup retries every half-second during initialization, stopping when the
API is ready or after ten seconds.
These are undocumented player signals and require rechecking when YouTube changes
its player. Ad inventory or the presence of an ad container does not establish
that an ad is playing.

Ad samples update transport state while preserving Music's content clock,
metadata, like status, video availability, and queue. Ad metadata does not consume
the observer's next content-change notification. After observing a distinct
creative ID, both players retain ad state across subsequent creatives until the
requested content returns in metadata and the physical media binding. Ads that
retain the content ID rely on the player's ad signals.
End events and recovery seek/resume decisions use the same detector.

Both playback services ignore user and system seek requests during ads. Music
also rejects a delayed seek snapshot if ad state changed while it was being read.
The Music mini-player disables its seek slider until content returns.

During ads, both native player bars replace the content timeline with a yellow
`Ad` badge. Content timestamps and player-bar seeking return when content resumes;
the selected song or video metadata stays visible throughout the ad.

### 5. Track-End Handling

Natural track completion is handled by a dedicated bridge event:

```javascript
bridge.postMessage({
    type: 'TRACK_ENDED',
    observerEpoch: observerEpoch,
    documentID: documentID,
    videoId: mediaIdentityUncertain ? '' : mediaVideoId,
    mediaGeneration: mediaGeneration,
    mediaIdentityUncertain: mediaIdentityUncertain
});
```

Swift consumes each `(observerEpoch, mediaGeneration)` ended occurrence once and
validates that its media-bound `videoId` still matches the expected queue song.
Duplicate or older events therefore cannot double-advance repeated queue entries.
If an ended `<video>` element is replayed, the observer advances only the occurrence
generation without prematurely rebinding its media identity.

If Kaset previously confirmed that the expected next song was injected into
YouTube Music's native **Up Next** queue, `handleTrackEnded(observedVideoId:)`
lets YouTube Music auto-advance natively and only updates Kaset's queue pointer.
If injection is missing, stale, or failed, Kaset falls back to deterministic
`next()` / `play(song:)` navigation instead of trusting the web queue.

Track-end processing waits for native queue maintenance only when no successor has
been materialized yet. The wait is generation-scoped and wakes when maintenance
finishes, is canceled/replaced, or either an external edit or maintenance itself
inserts a usable successor. Queue replacements invalidate stale maintenance, while
task-local ownership prevents maintenance's own mix/Smart Shuffle mutations from
canceling their originating task.

## Track Changing

When the user plays a different track:

1. `pendingPlayVideoId` changes.
2. SwiftUI updates the active `PersistentPlayerView`.
3. `SingletonPlayerWebView.loadVideo(videoId:)` pauses the current element,
   refreshes autoplay/volume bootstrap state, and tries YouTube Music's SPA
   router.
4. If router navigation fails and this is still the latest load generation,
   Kaset falls back to a full watch URL load. The fallback uses
   `window.location.replace` when a playback document already exists, or
   `WKWebView.load` for the initial document.

Manual `next()` and `previous()` always update Kaset's local queue state first
and use deterministic Kaset navigation:

- `next()` advances to the next Kaset queue entry and uses `play(song:)` /
  `loadVideo(videoId:)` instead of relying on YouTube Music's ambient Next
  button. This prevents stale web queue state from repeating the current song or
  jumping backward.
- `previous()` uses the queue stack / restart-threshold behavior and does not
  blindly inherit YouTube Music's ambient previous item.
- Standalone artist episodes remain outside Kaset's local queue and ignore
  queue-navigation fallthrough.

Native **Up Next** injection is used for natural track-end auto-advance, not for
manual Next button presses.

Replacement navigation prevents old YouTube watch pages from accumulating in
WebKit's back-forward/page cache. See
[ADR-0034](adr/0034-replace-playback-navigation.md) for the measurement and
tradeoff record.

When the WebView reports a new `videoId`, Kaset treats that as authoritative
even if the DOM title/artist are still stale. This avoids a race where YouTube
switches tracks before the player bar text catches up.

## Playback Preferences and Audio Quality

`MusicPageScript.bootstrap` runs at document start and stores the volume, the
media-control style (`window.__kasetUseNextPrev`), and the preferred
`SettingsManager.PlaybackAudioQuality` (`window.__kasetPlaybackAudioQuality`)
before YouTube's player boots. When a setting changes, `SingletonPlayerWebView`
reinstalls the user scripts for future documents and evaluates
`MusicPageScript.preferences` on the current page, so the playing song follows
the new setting immediately.

| Script | Injection timing | Purpose |
|--------|------------------|---------|
| `MusicMediaSessionScript.wrapper` | document start | Wraps `navigator.mediaSession.setActionHandler` so play, pause, and seek stay owned by Kaset, and next/previous follow the control style. |
| `MusicMediaSessionScript.override` | document end | Installs Kaset's media-session handlers, which post `REMOTE_*` bridge messages. |
| `MusicMediaSessionScript.audioQuality` | document end | Asks the YouTube player APIs to use the preferred audio quality, and reapplies it on media lifecycle events and DOM changes. |

The audio-quality script probes `ytmusic-player`, its `playerApi`,
`#movie_player`, and `window.yt.player`, and calls `setAudioQuality(value)` and
`setOption(...)` with the known option paths:

| Kaset setting | YouTube value |
|---------------|---------------|
| `.auto` | `AUDIO_QUALITY_AUTO` |
| `.low` | `AUDIO_QUALITY_LOW` |
| `.normal` | `AUDIO_QUALITY_MEDIUM` |
| `.high` | `AUDIO_QUALITY_HIGH` |

YouTube may still choose the final stream based on account entitlement,
availability, network conditions, or player policy, so this is a preference
request, not a guarantee. For the stream selected by the web player,
open Stats for Nerds in a browser session.

## Background Audio

### Window Close Behavior

By default, closing a window destroys its view hierarchy, killing the WebView. We prevent this:

```swift
// AppDelegate.swift
extension AppDelegate: NSWindowDelegate {
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)  // Hide instead of close
        return false          // Don't actually close
    }
}
```

### App Lifecycle

```swift
func applicationShouldTerminateAfterLastWindowClosed(_:) -> Bool {
    return false  // Keep app running when window hidden
}
```

### Reopening Window

```swift
func applicationShouldHandleReopen(_:, hasVisibleWindows:) -> Bool {
    if !hasVisibleWindows {
        for window in NSApplication.shared.windows where window.canBecomeMain {
            window.makeKeyAndOrderFront(nil)
            return true
        }
    }
    return true
}
```

### Flow Summary

| Action | Result |
|--------|--------|
| Close window (⌘W) | Window hides, audio continues |
| Click dock icon | Window reappears, same audio |
| Quit app (⌘Q) | App terminates, audio stops |

## JavaScript Bridge

### Observer Script

Injected into every watch page. The real script is more defensive than the
minimal version below:

```javascript
(function() {
    'use strict';
    const bridge = window.webkit.messageHandlers.singletonPlayer;
    let lastTitle = '';
    let lastArtist = '';
    let lastVideoId = '';

    function currentVideoId() {
        const player = document.querySelector('ytmusic-player');
        const data = player?.playerApi?.getVideoData?.();
        return data?.video_id || data?.videoId || '';
    }

    function sendTrackEnded() {
        bridge.postMessage({
            type: 'TRACK_ENDED',
            videoId: lastVideoId || currentVideoId()
        });
    }

    function sendUpdate() {
        const video = document.querySelector('video');
        const progressBar = document.querySelector('#progress-bar');
        const title = /* DOM title, or player API title if DOM is stale */;
        const artist = /* DOM artist, or player API artist if DOM is stale */;
        const videoId = currentVideoId();
        const trackChanged =
            (title !== '' && (title !== lastTitle || artist !== lastArtist))
            || (videoId !== '' && videoId !== lastVideoId);

        if (trackChanged) {
            if (title !== '') {
                lastTitle = title;
                lastArtist = artist;
            }
            if (videoId !== '') {
                lastVideoId = videoId;
            }
        }

        bridge.postMessage({
            type: 'STATE_UPDATE',
            isPlaying: video ? !video.paused : false,
            progress: parseInt(progressBar?.getAttribute('value') || '0'),
            duration: parseInt(progressBar?.getAttribute('aria-valuemax') || '0'),
            title: title,
            artist: artist,
            videoId: videoId,
            trackChanged: trackChanged
        });
    }
})();
```

### Message Handler

```swift
func userContentController(_:, didReceive message: WKScriptMessage) {
    guard let body = message.body as? [String: Any],
          let type = body["type"] as? String
    else { return }

    Task { @MainActor in
        if type == "TRACK_ENDED" {
            await playerService.handleTrackEnded(
                observedVideoId: body["videoId"] as? String
            )
            return
        }

        playerService.updatePlaybackState(...)
        playerService.updateTrackMetadata(...)
    }
}
```

### Queue Authority

Kaset treats its own queue as the source of truth whenever one exists:
- `handleTrackEnded(observedVideoId:)` keeps the outgoing queue entry visible until
  the expected native next media identity is confirmed
- `updateTrackMetadata(...)` accepts `videoId`-only transitions even if the DOM
  metadata is temporarily blank or stale
- Playback progress/duration is accepted only when the observer's media-bound
  video ID and generation match the active queue entry; logical metadata changes
  cannot assign the outgoing media element's near-end state to the next song
- If YouTube advances to an unexpected track near the end of a song, Kaset
  replays the expected queue track instead of inheriting YouTube autoplay
- At the end of a non-repeating queue, Kaset marks playback ended rather than
  allowing autoplay to continue into unrelated tracks. If more playlist pages are
  still loading, playback continues with the first song to arrive, unless the user
  has paused, replayed, sought or started something else in the meantime
- In smart shuffle mode the queue may also contain ephemeral `.suggested`
  entries, which are stripped before persistence (see [Smart Shuffle](#smart-shuffle))

### Native Web Queue Injection

For gapless-style transitions, Kaset mirrors the current expected next song into
YouTube Music's native **Up Next** queue:

1. `syncWebQueue()` runs only when playback is stable (`.playing` or `.paused`)
   and no main-document navigation is in progress.
2. `SingletonPlayerWebView.injectNextSong(videoId:afterVideoId:)` opens the player-bar menu,
   waits for the action menu to mount, positively identifies **Play next**, temporarily
   replaces that item's `queueAddEndpoint` target, invokes its native click path, and
   immediately restores the endpoint. The source video in the menu endpoint must still
   match Kaset's current queue song.
3. The script preserves rendered queue-row occurrences, accepts an already aligned queue without another click, otherwise requires the
   queue to change after the click, and reports success only when the target is the actual
   next row. This avoids false confirmation from later duplicate video IDs.
4. Swift promotes `pendingWebQueueInjectionVideoId` to `injectedWebQueueVideoId`
   only if that readback result still matches the currently expected next entry.
5. At natural end, Kaset waits for the media-bound observer to report the same target
   before moving its visible queue pointer. Unexpected media, a bounded timeout, or
   changed source/target queue adjacency triggers deterministic navigation to the
   current expected next entry.
6. Any deterministic navigation, queue replacement, empty queue persistence, or
   stale result clears both Swift-side and page-side injection state.

Important invariants:

- A pending injection is not trusted for playback decisions.
- Injection dispatch never mutates unrelated JSON payloads and fails closed when
  the source track changes or queue readback does not confirm the expected insertion.
- Queue readback confirmation authorizes a native handoff attempt; actual queue state
  advances only after media-bound target confirmation.
- Duplicate video IDs are handled by clearing the consumed marker so the next
  queue entry can be injected again.
- If injection fails, times out, or becomes stale, Kaset prioritizes correctness
  and falls back to deterministic navigation. This may not be gapless, but it
  prevents Kaset's UI/persistence from diverging from actual playback.

## Mini Player UI

A small toast in the bottom-right corner:

| State | Size | Purpose |
|-------|------|---------|
| Visible | 160×90 | User clicks to interact |
| Hidden | 1×1 | WebView stays in hierarchy |

```swift
.frame(
    width: playerService.showMiniPlayer ? 160 : 1,
    height: playerService.showMiniPlayer ? 90 : 1
)
```

### Auto-Dismiss

When playback starts, the mini player auto-dismisses:

```swift
// In Coordinator
if isPlaying && playerService.showMiniPlayer {
    playerService.confirmPlaybackStarted()
}
```

## Common Issues

### Multiple Audio Streams

**Cause**: Multiple WebViews created

**Solution**: Singleton pattern ensures one WebView

### Audio Stops on Window Close

**Cause**: WebView destroyed with view hierarchy

**Solution**: `windowShouldClose` returns `false`, hides instead

### Track Not Changing

**Cause**: `updateNSView` not called

**Solution**: Pass `videoId` as parameter to trigger SwiftUI updates

### Playback Pauses Right After a Track Starts

**Cause**: YouTube Music's idle prompt ("Video paused. Continue watching?"). Kaset never sends the
page keyboard or mouse input, so after a long session the page treats the listener as idle and
pauses about a second into a track, behind a dialog nobody can see in the hidden WebView.

**Solution**: `PlaybackIdlePromptScript` keeps the page's activity clock (`window._lact`) current
while media plays and confirms the prompt if it still opens. See
[ADR-0063](adr/0063-answer-youtube-music-idle-prompt.md).

### No Playback

**Cause**: User interaction required by YouTube

**Solution**: Mini player toast allows user to click play

## User Agent

We use Safari's user agent to avoid "browser not optimized" warnings:

```swift
static let userAgent = """
    Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) \
    AppleWebKit/605.1.15 (KHTML, like Gecko) \
    Version/17.0 Safari/605.1.15
    """
```

## Debugging

Enable WebView inspector in Debug builds:

```swift
#if DEBUG
    webView.isInspectable = true
#endif
```

Right-click the mini player → "Inspect Element" to debug JavaScript.

## Infinite Mix

When playing artist mixes (`RDEM...` playlists), the app supports infinite queue loading:

### How It Works

1. **Initial Load**: `playWithMix()` fetches ~50 songs via the `next` endpoint
2. **Continuation Token**: The API returns a `nextRadioContinuationData.continuation` token
3. **Auto-Fetch**: When ≤10 songs remain in queue, `fetchMoreMixSongsIfNeeded()` loads more
4. **Duplicate Filter**: New songs are filtered to prevent duplicates
5. **Repeat**: Process continues until no more continuation tokens

### Key Components

| Component | Purpose |
|-----------|----------|
| `RadioQueueResult` | Holds songs + continuation token |
| `mixContinuationToken` | Stored in `PlayerService` |
| `isFetchingMoreMixSongs` | Prevents concurrent fetches |
| `fetchMoreMixSongsIfNeeded()` | Triggered on `next()` and `playFromQueue()` |

### State Reset

The continuation token is cleared when:
- Playing a regular queue (`playQueue`)
- Playing song radio (`playWithRadio`)
- Clearing the queue (`clearQueue`)

This prevents infinite fetch from triggering on non-mix playback.

## Smart Shuffle

Shuffle is tri-state: `enum ShuffleMode { off, on, smart }` on `PlayerService`,
with a computed `shuffleEnabled: Bool { mode != .off }` shim so existing readers
(WebQueueSync, UI, scripting) are unchanged. Binary controls (`⌘S`, menu,
mini-player, AppleScript, AI) only toggle on↔off; only the player-bar control
cycles `off → on → smart → off`, and it skips `smart` when the feature is
disabled in Settings. See [ADR-0025](adr/0025-smart-shuffle.md) for the rationale.

### Rolling window

In `smart` mode, `MusicQueueLoader.fillSmartWindow()`
keeps a configurable number of recommended tracks queued ahead. It is idempotent
and rolling — it runs when entering smart mode and again on every track advance.
`nextSuggestionSlot()` scans the upcoming entries for the next gap that still needs
suggestions; for each slot it seeds `getRadioQueue(videoId:)` from the original
track *immediately preceding* the slot (so picks stay locally coherent across a
multi-genre playlist), dedupes candidates by `videoId` against the live queue, and
inserts up to `burst` entries marked `QueueEntry.source = .suggested`. Because radio
has no continuation token, the window tops up by re-seeding from later originals
rather than paginating. Leaving smart mode strips not-yet-played suggestions.

A queue started with the modern playlist header's Shuffle button sets `PlaybackQueue.excludesSuggestions`,
so it stays limited to that playlist even in `smart` mode. The flag is saved with the
session and cleared when the shuffle mode changes or another queue starts.

| Setting (`SettingsManager`) | Range / default | Purpose |
|------------------------------|-----------------|---------|
| `smartShuffleEnabled` | `Bool`, `true` | Whether the player-bar control can cycle into smart |
| `smartShuffleSuggestEveryN` | `1...6`, `3` | Insert a suggestion slot every N originals |
| `smartShuffleBurst` | `1...5`, `1` | Suggestions inserted per slot |
| `smartShuffleSuggestionsAhead` | `5...100`, `20` | How many suggestions to keep queued ahead |

### Suggestions are ephemeral

Suggested entries are never persisted. `saveQueueForPersistence()` strips
`.suggested` entries before saving (keeping the currently-playing track so resume
mid-track works), and the window is regenerated automatically from live playback
context once a session restores in smart mode (and again on the next advance) —
avoiding a stale snapshot fighting the rolling window. Suggested tracks carry a
brand-accent "sparkles" marker on all three queue surfaces (popup, side panel,
mini player). Disabling Smart Shuffle in Settings stops further top-ups
immediately, and a persisted `smart` mode falls back to `on` on launch when the
feature is off.

## Video Mode

For floating video window functionality, see [docs/video.md](video.md).

## Future Improvements

- [x] Queue management (next/previous)
- [x] Infinite mix loading
- [x] Smart Shuffle (tri-state shuffle with rolling recommendation window)
- [x] Video mode (floating video window)
- [x] Seek support via JavaScript
- [x] Volume control
- [x] Now Playing in Control Center (via WKWebView media session + remote commands)
