# ADR-0062: AirPlay for native music playback

## Status

Accepted

## Context

Native playback ([ADR-0058](0058-experimental-native-audio.md)) used to switch to WebKit when the AirPlay picker opened. A receiver belongs to the player that selected it, and Kaset replaces its native player when a crossfade ends, the audio quality changes or a track falls back. Moving to WebKit kept one player for every track, but gave up the native stream.

`AVRoutePickerView` selects a receiver for one `AVPlayer`. Public API does not say whether an `AVPlayer` sends audio to a receiver, because `isExternalPlaybackActive` covers video only. It also cannot move a selection to another player.

## Decision

`NativeAirPlay` owns one route for the app run. A player that never plays anything is attached to an `AVRoutePickerView`, which gives it an audio output context. Kaset assigns that context to every native player, including the incoming player of a crossfade, so the selection survives track and player changes.

- **Picker.** The AirPlay button places the transparent picker view behind itself and clicks it, so the system popover opens at the button. Nothing is created until the first use.
- **Private API.** Reading and assigning `AVPlayer.outputContext`, its devices and its change notifications is private. Each selector is checked at run time. If the output context is missing, the button switches to WebKit as before.
- **Audio only.** Native players allow external playback only for a music video ([ADR-0066](0066-native-music-video.md)). Otherwise a receiver that supports AirPlay video, such as an Apple TV, opens its own video player for the audio stream and shows no artwork. As audio, the receiver shows Kaset's Now Playing entry, which includes the track's artwork ([ADR-0050](0050-single-now-playing-entry.md)).
- **Transitions.** Crossfade needs two players at once, so tracks change gapless while a receiver is connected. Connecting during a crossfade ends it. The saved setting returns when it disconnects.
- **WebKit fallback.** WebKit runs in another process and cannot use the native route. When a track must move to WebKit while a receiver is connected, Kaset keeps it paused and opens the WebKit picker once the page is ready, instead of playing from the Mac's speakers. A track that was playing resumes when the listener picks a receiver there. Pressing Play before that picker opens waits for it too. Once the listener plays on the Mac anyway, later WebKit tracks do not ask again until native playback resumes or a receiver is picked in WebKit. If the WebKit process ends while both routes have a receiver, the reloaded track waits for the picker in the same way. The next track that can play natively returns to the native route.
- **WebKit AirPlay.** A receiver selected in the WebKit picker keeps later tracks in WebKit, as described in [ADR-0010](0010-airplay-fix.md). WebKit briefly reports a disconnection while it changes sources, so Kaset waits five seconds and forgets the native route only if the web player is still disconnected and either has a track loaded or has been stopped. While a track is loading or failed to load, Kaset checks again every five seconds. Moving to another WebKit track restarts the wait. Returning to native playback sooner keeps the native route.

## Consequences

Premium accounts keep the 256 kbps stream over AirPlay. Mixed queues can stop at a track that needs WebKit until the listener picks the receiver again. A macOS update can remove the private API, which returns AirPlay to WebKit. The selection does not survive a relaunch.
