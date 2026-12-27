# ADR-0057: Play a song's video counterpart in the video window

## Status

Accepted. Amends the video availability rule in
[ADR-0056](0056-native-playback-signals.md).

## Context

YouTube Music keeps a song's audio recording (`ATV`) and its official music video (`OMV`) as
separate videos with different IDs. Songs played from albums, playlists, radio and the Songs search
results are audio recordings, and their video stream is static album art.

ADR-0056 enabled the Video button from `musicVideoType` alone, so it stayed off for every audio
recording, including songs that have a music video. Before ADR-0056 the button was on for those
songs, but the video window showed the playing recording, which is the album art.

A signed-in `next` request for a single video returns its row as a
`playlistPanelVideoWrapperRenderer`. `primaryRenderer` is the requested recording and
`counterpart[0].counterpartRenderer` is the other one: an `ATV` row lists its `OMV`, and an `OMV`
row lists its `ATV` (verified 2026-12-11, recorded in [`docs/api-discovery.md`](https://github.com/sozercan/kaset/blob/894b37484179f0a91abf6f22157893bd5a60a5ef/docs/api-discovery.md)).

YouTube Music's own Song/Video toggle switches recordings in the page. Kaset binds playback to the
video ID it loaded and treats any other ID as drift, so clicking that toggle would be reloaded away.
The toggle is also labelled in the UI language.

## Decision

- `Song.videoCounterpartId` holds the video counterpart of an audio recording. `SongMetadataParser`
  reads it from the `next` wrapper row for `ATV` tracks whose counterpart has video content, and
  sets `Song.hasVideo` to whether the track or its counterpart has video. `hasVideo == nil` means
  this has not been resolved.
- `Song.hasVideoContent`, which drives the Video button, is also true when a counterpart is known.
- `MusicTransport` fetches `next` metadata for a track whose video state is unresolved
  (`hasVideo == nil` and the type is not a video type). Search results leave `hasVideo` unset for
  non-video types so the fetch resolves them.
- While `PlayerService.showVideo` is on, `MusicTransport` loads the counterpart's video ID for the
  current track in place of the track's own. `syncVideoRecording()` reloads at the current position
  when the video window opens or closes, when a `next` response resolves a counterpart while the
  window is open, and after a gapless handoff, keeping the play/pause intent. When the track has
  ended, it defers the load instead, so the track stays ended and Play starts the selected recording
  from zero. Replaying the current song compares the song's own video ID, not the loaded recording.
  The current track, the queue entry, the like status and scrobbling stay those of the song.
- A decoded `ATV` song without a counterpart has its stored `hasVideo == false` treated as
  unresolved, because builds before this change stored `false` for every audio track. Restored
  audio tracks without a video are fetched again once after launch.
- `MusicWebSync` reports a counterpart's playback state under the song's video ID, so progress,
  scrobbling and lyrics keep following the current track.

## Consequences

### Positive

- The Video button works for songs that have a music video and shows the video, not album art.
- No dependency on the page's Song/Video toggle or its labels.

### Negative

- Opening or closing the video window reloads the recording, with a short gap in audio.
- The audio and video recordings can differ in length and arrangement. Kaset keeps the position in
  seconds, so the video can start slightly off the musical position, and synced lyrics follow the
  audio recording's timing while the video plays.
- An audio track's first play needs the `next` response before the button enables.
