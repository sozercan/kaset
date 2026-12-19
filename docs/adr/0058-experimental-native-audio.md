# ADR-0058: Experimental native music playback

## Status

Experimental. Extends [ADR-0035](0035-gapless-playback-native-queue.md) for AAC streams.

## Context

Kaset normally plays music through the YouTube Music web player. Direct AAC streams
can also play in AVFoundation. We want to evaluate startup, seeking and transitions
without changing the default or depending on a separate media runtime.

## Decision

Enable **Native Audio (Experimental)** in Settings → Music → Audio. WebKit remains
the default. **Playback Details** is hidden by default. To enable it, right-click
the music player controls and check **Playback Details** under **Show in Player Bar**.
During playback, click the waveform or globe in the player bar. The details show
the selected AAC bitrate and request type, or the reason WebKit took over. An
account request identifies the request path and does not confirm Premium access.
The next track’s readiness and transition are separate from the current stream.
Its details take over when the transport promotes that queue entry.

Kaset first requests each track as a guest in an ephemeral session. If YouTube
returns `LOGIN_REQUIRED` and the listener is signed in, Kaset retries once through
the Music API client with the selected account. This applies to both playback
and preparation of the next track. Guest mode never uses the account. A change
of account invalidates the lookup, and a denied player request leaves the rest
of the Music session intact.

Both paths require a playable response matching the requested recording, with
no ads, live content or DRM on the selected format. The guest path uses direct
AAC streams. The Music account path also accepts `signatureCipher` and URLs
with an `n` parameter. Media URLs must use HTTPS and a subdomain of `googlevideo.com`.

Low selects the lowest bitrate and the other settings select the highest
available AAC bitrate. Kaset passes only the stream URL to AVFoundation.
It excludes player responses from the API cache and URLs from the saved queue.

For these Music URLs, Kaset loads the public player script from the versioned
path on `music.youtube.com` using a cookie-free ephemeral session. A fresh
JavaScriptCore context runs the [bundled EJS solver](https://github.com/yt-dlp/ejs/tree/0.9.0)
off the main actor. It receives the script and the relevant input strings only.
No native bridges, credentials or complete media URLs are exposed to JavaScript.
Only the prepared player code is reused in memory. Kaset rechecks the path
after an hour or on media refresh. If the script fails, a compatible direct
stream from the same response can still play. Playback Details distinguishes
script failure from missing AAC.

The packaged solver includes its dependency licenses alongside the script.
To reproduce `PlayerSolver.js`, check out the revision in
`Sources/MusicStream/Resources/PlayerSolver-LICENSE.txt` and run the following
in that checkout.

```sh
npm ci --ignore-scripts
node_modules/.bin/esbuild src/yt/solver/main.ts --bundle --minify --format=iife \
  --global-name=solver --legal-comments=none --outfile=PlayerSolver.js
```

Refresh the notices when updating the solver. Kaset itself needs no Node installation.

AVQueuePlayer owns decoding, buffering and audio output. Kaset retains control of
the queue, playback intent and track identity. It prepares at most one next item.
The transport decides which queue entry plays next. Preparation is keyed by
queue entry, recording and transition settings. Queue edits and repeat changes
discard obsolete preparation. Two entries can play the same recording.

### Track transitions

Gapless is the default for Native Audio. Once the next item is queued,
AVQueuePlayer advances automatically. The end notification lets Kaset commit
the queue change and adopt the running item without pausing it. After a seek
in the previous track, the incoming clock can stall just below zero or skip
the opening. Kaset seeks to zero if the gapless handoff starts at a negative
position or more than half a second into the track.
When no successor is queued, the player pauses at the end and the transport
handles repeat, Mix continuation or the end of the queue.

Playback Details shows **Loading…** while resolving the next gapless stream.
Once the item is in AVQueuePlayer, it shows **Queued** until AVFoundation reports
**Ready** or **Unavailable**. A remote item can stay queued until the current
track is close to its end.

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

A failed media item or ten seconds without progress while playing allows
one fresh URL lookup for that load. It keeps the recording, quality, request
type and original account scope, including after a queue handoff. A second
failure, an unsupported response or a timeout before a URL is available sends
that load to WebKit at the latest position with the current play or pause intent.
After fallback, Kaset checks the next track for native playback before handing
it to WebKit. Video, explicit podcast playback
and the equalizer use WebKit. Opening the AirPlay picker switches playback to
WebKit first, so the selected receiver belongs to the same player across tracks.
The regular YouTube player is unchanged.

## Consequences

YouTube can associate signed-in player requests with the account, including
requests for the next track. Native playback sends no watch-time updates.
Signing in does not guarantee a playable stream or Premium quality. Web extensions
cannot affect the native stream. Turning off the experiment returns playback to
WebKit. YouTube can change stream availability independently of the installed app.

Run `swift run api-explorer audio-probe dQw4w9WgXcQ` to exercise muted guest
playback and seeking. Use `swift run api-explorer audio-probe-signed-in <videoId>`
to check the signed-in request independently. The offline tests use temporary
silent WAV files and the real AVFoundation player to cover playback and queue
transitions.
