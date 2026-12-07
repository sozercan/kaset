# ADR-0055: Native lyrics timing, video availability, like status, and teardown pauses

## Status

Accepted. Supersedes the "Playback Synchronization" section of
[ADR-0012](0012-synced-lyrics-architecture.md).

## Context

The hidden YouTube Music WebView reported more than playback state:

- **Video availability.** Every `STATE_UPDATE` scanned every button on the page
  (`querySelectorAll('tp-yt-paper-button, button, [role="button"]')` plus `textContent`) for a
  "Song"/"Video" toggle. The scan ran at least twice a second while playing, only matched the
  English labels, also matched audio-track (`ATV`) songs that have a companion video, and
  overwrote the API-derived value on every update even though `docs/video.md` documented the API as
  authoritative.
- **Like status.** The observer read the player bar's like renderer or toggle buttons and Swift
  applied the first value it saw after a track change. The selectors break whenever YouTube
  redesigns the player bar.
- **Synced lyrics timing.** While a lyrics view was open, an in-page `setTimeout` loop (50–250 ms)
  read `video.currentTime` and posted `LYRICS_LINE` whenever the current line or gap changed.
- **Teardown.** Both playback WebViews paused with `document.querySelector('video')?.pause()`, which
  misses `<audio>`, Web Audio, iframes, and any second media element.

Kaset already has native sources for all of this: `MusicVideoType` and like status from the `next`
endpoint (`SongMetadataParser`), the like-status cache, the authoritative `STATE_UPDATE` clock, and
WebKit's `pauseAllMediaPlayback(completionHandler:)`.

## Decision

### Video availability and like status

- `STATE_UPDATE` no longer carries `hasVideo` or `likeStatus`; the button scan and like scraping are
  gone. The player-bar mutation observer no longer watches `like-status`.
- After each accepted state update, `PlayerService.syncVideoAvailabilityWithCurrentTrack()` sets
  `currentTrackHasVideo` from the current track: `musicVideoType.hasVideoContent`, then
  `Song.hasVideo`, then `false`. Only official music videos (`OMV`) enable the video button, as
  documented in `docs/video.md`.
- Like status comes from the like-status cache, the song's parsed `likeStatus`, and
  `fetchSongMetadata`. Media keys, Now Playing, and in-app buttons already write through
  `SongLikeStatusManager`, so they are unaffected.
- Songs carry feedback tokens only when they came from a `next` response, which also carries
  `musicVideoType` and like status. `needsNativePlaybackMetadata(_:)` is therefore the same test
  `play(song:)` already used: the song has no feedback tokens. Tracks that start without a user
  play call get a one-shot `fetchSongMetadata` when they need it: native queue advances
  (`advanceQueueStateForNativeNavigation`, which covers radio queues) and tracks the page
  autoplays outside the queue (`updateTrackMetadata`). The follow-up is cancelled when another
  track replaces it, and the existing `fetchSongMetadata` guards drop results for a track that is
  no longer current. User-initiated plays keep their existing fetch rule.

### Synced lyrics timing

- The in-page lyrics poll, `window.startLyricsPoll`/`stopLyricsPoll`, and the `LYRICS_LINE` message
  are removed. `STATE_UPDATE` gains `playbackRate`.
- `SyncedLyricsPlaybackClock` anchors on each accepted `STATE_UPDATE` (progress, `isPlaying`, rate,
  media video ID, and the time Swift received the message). While playing, position is
  `anchor + elapsed × rate`.
- Extrapolation stops one second (the observer's forced update interval) after the last anchor.
  A playing anchor whose position has not moved more than 5 ms after at least 150 ms is treated as
  a stall, and the position holds at that anchor until progress moves again, so repeated stalled
  samples cannot flicker the highlight across a line boundary. Seeks and media changes re-anchor without
  counting as stalls. Paused anchors never advance, and an accepted ad sample holds the position
  where it is, matching the old poll, which ignored ad samples. `PlayerService.seek` re-anchors
  immediately so tapping a line does not wait for the page's `seeked` update. Starting a track's
  lyrics discards an anchor that belongs to a different video, so lyrics that load before the new
  track's first update (for example during a pre-roll ad) show no highlight instead of the previous
  track's position.
- `SyncedLyricsTimeline` (owned by `PlayerService`) publishes `currentLyricsLineIndex` and
  `currentLyricsDisplayTimeMs` only when playback crosses a line or gap boundary, as the poll did.
  It schedules a single main-actor task for the next boundary, and only while a lyrics view holds a
  lease, synced lyrics are loaded, and the clock is advancing.

### Teardown pauses

- `tearDown()` on both playback WebViews runs its page cleanup (`__kasetAirPlayNavigationRetry`
  cancellation or `__kasetStopYTExtraction`), then calls `pauseAllMediaPlayback`, then loads the
  blank document. Both messages are queued to the web process before the blank load, in that order.
- Paths that keep a surviving document after a failed navigation still run the media suppression
  script, which sets `__kasetPlaybackSuppressed` and the autoplay flags that later navigation
  relies on, and now also call `pauseAllMediaPlayback`.

## Consequences

### Positive

- No per-update DOM scan and no lyrics timer in the page; video availability no longer depends on
  English button labels, and like status no longer depends on player-bar selectors.
- Teardown pauses every media element in every frame without a selector.
- Lyrics timing, video availability, and like resolution are unit-tested in Swift.

### Negative

- Tracks that start without a user play call and lack metadata cost one `next` request each.
- Like status and video availability for such tracks appear when that request returns, not when
  the page renders its player bar.
- Lyrics highlighting depends on the state update cadence (about every 500 ms while playing). After
  a stall ends, the highlight can lag by up to one update.
- Audio-track songs that have a companion video no longer enable the video button.

### Neutral

- `PlayerService.updateLikeStatus(_:)` remains on the protocol but no longer has a WebView caller.
- The unused `LYRICS_TIME` handler is left in place.
