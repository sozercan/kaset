# ADR-0058: Experimental native music playback

## Status

Experimental. Extends [ADR-0035](0035-gapless-playback-native-queue.md) for direct AAC streams.

## Context

Kaset normally plays music through the YouTube Music web player. Direct AAC streams
can also play in AVFoundation. We want to evaluate startup, seeking and transitions
without changing the default or depending on a separate media runtime.

## Decision

Enable **Native Audio (Experimental)** in Settings → Music → Audio. WebKit remains
the default. During playback, open **Playback Details** from the waveform or globe
in the player bar, the badge in Now Playing, or Music settings. The details show
the selected AAC bitrate, or the reason WebKit took over.
The next track’s readiness and transition are separate from the current stream.
Its details take over when the transport promotes that queue entry.

Kaset requests each track as a guest in an ephemeral session, for both playback
and preparation of the next track. The request carries the anonymous visitor ID
that YouTube issued in an earlier response. Kaset keeps that ID in memory for
the app run. Without one, YouTube answers most requests with a sign-in
challenge. After such a challenge Kaset replaces the ID once and tries again.
A track that still requires sign-in plays in WebKit. The signed-in Music player
returns only ciphered streams, which AVFoundation cannot play, so Kaset does
not request streams with the account.

Kaset requires an AAC stream for the requested recording. Low selects the
lowest average bitrate and the other settings select the highest. A video with
dubbed audio plays its original track, or its default track when none is marked
original. Kaset passes only the stream URL to AVFoundation. It excludes player
responses from the API cache and URLs from the saved queue.

YouTube serves each AAC stream as one file and as HLS segments. Kaset plays the
segments of the selected track and falls back to WebKit when the response has
no HLS manifest. It never plays the file. AVFoundation reported twice the real
length for every file tested and did not end the item when its audio did. The
file is a fragmented MP4 whose header states the full length, and AVFoundation
appears to add the fragments to it. For some visitor IDs YouTube also refuses
the file past the first mebibyte.

### Play history

When a personal account is signed in, Kaset reports each native play as the web
player does, so the track reaches the listening history and recommendations.
Once the track is heard, Kaset asks the Music player for the track with the
account and the current player script’s signature timestamp, then opens the
playback address in that response. It reports the time listened on the schedule
in the response, and once more when the track ends or is left. A move backwards,
or a jump more than about five seconds beyond the time since the last sample,
starts a new stretch, and a track that plays again is a new play. Kaset reads the timestamp from YouTube’s player script, at most once
an hour, and downloads the script again only when its version changes. Guest
mode sends none of these requests. The stats requests carry only the session
cookies, so Kaset sends them only while the WebKit session is verified for the
selected account ([ADR-0023](0023-brand-account-history-session-switch.md)).
Nothing is sent during an account switch or after a failed one. A track that
starts while the session is being confirmed at launch waits for it, and one
that starts before the account list has loaded is not reported. A change of
account ends the report, and a denied request leaves the rest of the Music
session intact.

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

YouTube can link the guest requests of one app run through the visitor ID, and
associates the play reports with the account. Native playback stays at the
guest bitrate for Premium accounts. A report that fails is not retried, so that
play is missing from the history. The player script is about three megabytes.
Web extensions
cannot affect the native stream. Turning off the experiment returns playback to
WebKit. YouTube can change stream availability independently of the installed app.

Run `swift run api-explorer audio-probe dQw4w9WgXcQ` to exercise muted guest
playback and seeking. It prints the length AVFoundation reports. Use
`swift run api-explorer play-report-probe <videoId>` to check the signed-in
reporting addresses without reporting a play, and `play-report-send` with
`--confirm-history-write` to report one, which changes the account’s history. The offline tests use temporary
silent WAV files and the real AVFoundation player to cover playback and queue
transitions.
