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
- **Receiver volume.** A HomePod mini can keep playing at the same level when the player gain reaches zero. For a native route that reports a writable volume, Kaset reads the level from the output context and observes volume changes there. Only an explicit volume or mute command writes to the receiver. Selecting a route and changing tracks leave its level alone. Local player gain and WebKit keep their own setting.
- **Audio only.** Native players do not allow external playback. Otherwise a receiver that supports AirPlay video, such as an Apple TV, opens its own video player for the audio stream and shows no artwork. As audio, the receiver shows Kaset's Now Playing entry, which includes the track's artwork ([ADR-0050](0050-single-now-playing-entry.md)).
- **Transitions.** Crossfade needs two players at once, so tracks change gapless while a receiver is connected. Connecting during a crossfade ends it. The saved setting returns when it disconnects.
- **WebKit fallback.** WebKit runs in another process and cannot use the native route. When a track must move to WebKit while a receiver is connected, Kaset keeps it paused and opens the WebKit picker once the page is ready, instead of playing from the Mac's speakers. A track that was playing resumes when the listener picks a receiver there. Pressing Play before that picker opens waits for it too. Once the listener plays on the Mac anyway, later WebKit tracks do not ask again until native playback resumes or a receiver is picked in WebKit. If the WebKit process ends while both routes have a receiver, the reloaded track waits for the picker in the same way. The next track that can play natively returns to the native route.
- **WebKit AirPlay.** A receiver selected in the WebKit picker keeps later tracks in WebKit, as described in [ADR-0010](0010-airplay-fix.md). WebKit briefly reports a disconnection while it changes sources, so Kaset waits five seconds and forgets the native route only if the web player is still disconnected and either has a track loaded or has been stopped. While a track is loading or failed to load, Kaset checks again every five seconds. Moving to another WebKit track restarts the wait. Returning to native playback sooner keeps the native route.

## Consequences

The music volume popover shows the native receiver's reported name and percentage only when the selected route supports volume control. Unnamed receivers use the AirPlay label. Fullscreen and mini-player controls use the same target as the player bar.

Premium accounts keep the 256 kbps stream over AirPlay. Mixed queues can stop at a track that needs WebKit until the listener picks the receiver again. A macOS update can remove the private API, which returns AirPlay to WebKit. The selection does not survive a relaunch.

The receiver level also affects other listeners using that output. Some receivers provide volume control without a mute switch. Mute sets the level to zero and restores the last audible level for the same selection. If a newly selected receiver is already silent, use the slider to choose a level. Kaset forgets the previous level when the selection changes.

On the tested HomePod mini, the output context reported a change from zero to 10% after the first native item was inserted and before playback was established. If the listener explicitly mutes an audible receiver in Kaset before insertion, including while the first stream resolves, Kaset reasserts zero once for that reset on the same receiver and player within two seconds of insertion. Repeating a zero command preserves the request before insertion and keeps the original deadline after insertion. A genuine external change to exactly 10% during that brief startup interval looks identical. External changes apply normally once playback starts or the two seconds elapse.
