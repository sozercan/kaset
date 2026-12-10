# ADR-0056: Native lyrics timing, video availability, like status, and teardown pauses

## Status

Accepted. Supersedes the "Playback Synchronization" section of
[ADR-0012](0012-synced-lyrics-architecture.md).

## Context

The hidden YouTube Music WebView reported more than playback state:

- **Video availability.** Every `STATE_UPDATE` scanned every button on the page
  (`querySelectorAll('tp-yt-paper-button, button, [role="button"]')` plus `textContent`) for a
  "Song"/"Video" toggle. The scan ran on every state update and only matched the English labels.
  The toggle appears for official music videos and for audio-track (`ATV`) songs that YouTube Music
  links to an official music video; video mode clicks it to switch to that video.
- **Like status.** The observer read the player bar's like renderer or toggle buttons. The selectors
  break whenever YouTube redesigns the player bar.
- **Synced lyrics timing.** While a lyrics view was open, an in-page `setTimeout` loop (up to every
  250 ms) read `video.currentTime` and posted `LYRICS_LINE` whenever the current line or gap changed.
- **Teardown.** Both playback WebViews paused through scripts that query `video`/`audio` elements,
  which misses Web Audio and media in iframes.

Kaset already has native sources for all of this: `musicVideoType` and like status from the `next`
endpoint, the like-status cache, the `STATE_UPDATE` clock that `MusicWebSync` already accepts or
rejects by load token, and WebKit's `pauseAllMediaPlayback(completionHandler:)`.

## Decision

### Video availability and like status

- `STATE_UPDATE` no longer carries `hasVideo` or `likeStatus`. The button scan, the like scraping
  and their selectors are gone, and the player-bar mutation observer no longer watches
  `like-status` or `aria-pressed`.
- The `next` parsers record the linked video natively: a queue row wrapped in
  `playlistPanelVideoWrapperRenderer` whose `counterpart` is an `OMV` sets `Song.hasVideo = true`,
  and any other `next` row sets it to `false`. `hasVideo == nil` therefore means the linked-video
  state is unknown.
- `MusicTransport.begin` sets `currentTrackHasVideo` from `Song.hasVideoContent`: the track is an
  `OMV`, or `hasVideo` is true. The Video button reads only `currentTrackHasVideo`.
- Like status comes from the like-status cache, the song's parsed `likeStatus`, and
  `fetchSongMetadata`. `MusicTransport` fetches `next` metadata once for any track that becomes
  current without feedback tokens or with an unknown linked-video state, including gapless queue
  handoffs and queues saved by earlier versions. The fetched video fields are copied to every queue
  entry for that video.

### Synced lyrics timing

- The in-page lyrics poll, `window.__kaset.startLyrics`/`stopLyrics`, and the `LYRICS_LINE` message
  are removed. `STATE_UPDATE` gains `playbackRate`, and a `ratechange` forces an update.
- `SyncedLyricsPlaybackClock` anchors on each `STATE_UPDATE` that `MusicWebSync` applies (progress,
  whether Kaset wants and the page reports playback, rate, video ID, and the time Swift received
  it). While playing, position is `anchor + elapsed × rate`.
- Extrapolation stops one second (the observer's update interval) after the last anchor. A playing
  anchor whose position has not moved more than 5 ms after at least 150 ms is treated as a stall,
  and the position holds until progress moves again. Paused anchors never advance, and an ad sample
  holds the position where it is.
- `MusicTransport` re-anchors on a seek of the loaded track and clears the anchor when a track
  begins or playback stops, so new lyrics never show the previous track's position.
- `SyncedLyricsTimeline` (owned by `PlayerService`) publishes `currentLyricsLineIndex` and
  `currentLyricsDisplayTimeMs` only when playback crosses a line or gap boundary. It schedules a
  single main-actor task for the next boundary, and only while a lyrics view holds a lease, synced
  lyrics are loaded, and the clock is advancing.

### Teardown pauses

- `tearDown()` on both playback WebViews runs its page cleanup script, then calls
  `pauseAllMediaPlayback`, then loads the blank document.

## Consequences

### Positive

- No per-update DOM scan and no lyrics timer in the page. Video availability no longer depends on
  English button labels, and like status no longer depends on player-bar selectors.
- Teardown pauses every media element in every frame without a selector.
- Lyrics timing and video availability are unit-tested in Swift.

### Negative

- Like status and video availability for a track that starts without metadata appear when the
  `next` request returns, not when the page renders its player bar.
- Lyrics highlighting depends on the state update cadence (about every 500 ms while playing). After
  a stall ends, the highlight can lag by up to one update.
- Signed-out `next` responses omit the linked video, so in guest mode only official music videos
  enable the Video button.
