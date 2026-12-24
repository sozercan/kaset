# ADR-0066: Native playback for music videos

## Status

Accepted. Extends [ADR-0058](0058-experimental-native-audio.md) and
[ADR-0057](0057-song-video-counterpart.md).

## Context

Opening the video window moved a native song to WebKit. The song then lost its AirPlay route
([ADR-0062](0062-native-airplay.md)), so the listener had to pick the speaker a second time, and
later songs stayed in WebKit while that speaker was connected.

The HLS manifest that Kaset already requests for native songs also lists video. On 2026-12-23,
AVFoundation played and seeked the manifests of all six on-demand videos tested as a guest, with
the correct length. It chose H.264 at up to 1080p. Higher resolutions were listed only as VP9, and
AVFoundation did not select them.

## Decision

- While the video window is open, `NativeMusicPlayback` loads the video manifest of the recording
  that ADR-0057 selects. The same `AVQueuePlayer` plays it, so the position, the play or pause
  intent, the queue and the AirPlay route carry over. Closing the window loads the song again.
- The window shows an `AVPlayerLayer` while the track plays natively and the WebView otherwise.
- A manifest lists every dubbed language in one group, and AVFoundation would choose by the system
  language. For a dubbed video Kaset passes a copy of the manifest as a `data:` URL with only the
  original audio.
- Only a video allows external playback, so an AirPlay receiver shows a video full screen and keeps
  a song as audio.
- Kaset does not prepare the next track during a video. The next track normally closes the window
  and plays as audio, so gapless playback and crossfade resume after it.
- A video without a native stream plays in WebKit, as do live and sign-in-only videos and all video
  while the equalizer is on. Playback Details shows the reason.

`swift run api-explorer video-probe <videoId>` plays a video muted, seeks it, and prints its size and
audio language.

## Consequences

- Opening or closing the window still reloads the stream, with a short gap in audio.
- Native video stops at 1080p.
- Native video uses the guest AAC stream of about 128 kbps, also for Premium accounts.
- Web extensions cannot affect native video.
- The picture can start at a low resolution and sharpen within a few seconds.
- The regular YouTube player is unchanged.
