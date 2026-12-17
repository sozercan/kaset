# ADR-0058: Experimental native music playback

## Status

Experimental. Extends [ADR-0035](0035-gapless-playback-native-queue.md) for public audio.

## Context

Kaset normally plays music through the YouTube Music web player. Public AAC streams
can also play in AVFoundation. We want to evaluate startup, seeking and transitions
without changing the default or depending on a separate media runtime.

## Decision

Enable **Native Audio (Experimental)** in Settings → Music → Audio. The label beside
the switch shows the selected engine during playback. WebKit remains the default.

The app and the API explorer share a guest-only player request and format selector.
It uses an ephemeral session without account credentials. Only a direct HTTPS AAC
stream for the requested recording is eligible. Low selects the lowest bitrate,
and the other settings select the highest available guest AAC bitrate. Stream URLs
stay in memory and are never written into the saved queue.

AVQueuePlayer owns decoding, buffering and audio output. Kaset retains control of
the queue, playback intent and track identity. It prepares at most one next item.
The transport decides which queue entry plays next. Preparation is keyed by
queue entry, recording and transition settings. Queue edits and repeat changes
discard obsolete preparation. Two entries can play the same recording.

### Track transitions

Gapless is the default for Native Audio. Once the next item is queued,
AVQueuePlayer advances automatically. The end notification lets Kaset commit
the queue change and adopt the running item without pausing it. Some streams
advance the queued item’s clock after a seek in the previous track. A gapless
handoff that starts over half a second in rewinds to preserve the opening.
When no successor is queued, the player pauses at the end and the transport
handles repeat, Mix continuation or the end of the queue. Item status changes
signal readiness independently of periodic progress updates.

Linear and Smooth Crossfade overlap two native players. A second player prepares
the next track at zero volume. The selected duration defaults to five seconds
and ranges from one to twelve seconds. The overlap is limited to half of each
track. The ramp combines the incoming track’s elapsed time with the outgoing
track’s remaining time so a late start shortens the fade. Gains follow a linear
ramp or a smoothstep curve. The outgoing track owns the controls and metadata
until it ends. Pause and volume changes affect both players. Changes to style
or duration during a handoff apply to the following transition. Seeking away,
replacing the successor or leaving native playback cancels the overlap.

Transitions require two playable native items. Network delays, encoded silence
and WebKit fallback can still interrupt continuity. Repeat One restarts in place.
Automatic handoffs keep the incoming track’s position. A manual skip during
a crossfade plays the prepared track from the beginning.

An unsupported response, failed player item or ten seconds without progress while
playback is requested sends that load to WebKit at the latest position and with
the current play or pause intent. After fallback, Kaset checks the next track
for native playback before handing it to WebKit. Video, explicit podcast playback
and the equalizer use WebKit. Opening the AirPlay picker switches playback to
WebKit first, so the selected receiver belongs to the same player across tracks.
The regular YouTube player is unchanged.

## Consequences

Native plays do not use Premium audio entitlements or update YouTube watch
history. Web extensions cannot affect the native stream. Account actions and
library metadata still use the existing Music API client. Turning off the
experiment returns playback to WebKit. YouTube can change stream availability
independently of the installed app.

Run `swift run api-explorer audio-probe dQw4w9WgXcQ` to exercise muted playback and
seeking. The offline tests use temporary silent WAV files and the real AVFoundation
player to cover playback and queue transitions.
