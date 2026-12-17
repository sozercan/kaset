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
On track end the existing transport decides whether to repeat, stop or advance.
A prepared item can be promoted only for the selected queue entry and recording.
Queue edits cancel obsolete preparation. This can shorten transitions but does
not guarantee sample-accurate gapless playback.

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
