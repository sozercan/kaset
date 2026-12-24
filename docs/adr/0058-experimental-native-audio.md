# ADR-0058: Native music playback by default

## Status

Accepted. Extends [ADR-0035](0035-gapless-playback-native-queue.md) for direct AAC streams.

## Context

AVFoundation can play compatible AAC streams and prepare the next track for
gapless playback or crossfade. Some tracks and features still require the
YouTube Music web player.

## Decision

Kaset uses AVFoundation by default for eligible music and switches to WebKit
automatically when needed. Settings → Music → Audio controls playback quality
and track transitions. Kaset ignores the old Native Audio preference.

During playback, open **Playback Details** from the waveform or globe
in the player bar, the badge in Now Playing, or Music settings. The details show
the selected AAC bitrate, or the reason WebKit took over.
The next track’s readiness and transition are separate from the current stream.
Its details take over when the transport promotes that queue entry.

Unless the account path below applies, Kaset requests each track as a guest in
an ephemeral session, for both playback and preparation of the next track. The request carries the anonymous visitor ID
that YouTube issued in an earlier response. Kaset keeps that ID in memory for
the app run. Without one, YouTube answers most requests with a sign-in
challenge. After such a challenge Kaset replaces the ID once and tries again.
A track that still requires sign-in plays in WebKit.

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

### Premium audio

A guest receives AAC at about 128 kbps. A Premium account receives a second AAC
stream at about 256 kbps (itag 141) from the signed-in Music player. Unless the
quality setting is Low, Kaset asks that player for the track with the account
and the current player script’s signature timestamp, under the same
verified-session rule as play reports. It uses the response only when it lists
the 256 kbps stream and no ads. Otherwise, Kaset falls back to the guest stream.
Kaset gives the entire account lookup up to five seconds, leaving the rest of
the ten-second startup window for guest resolution and buffering.

After an on-demand track returns ads, Kaset skips Premium stream requests
for that account for the rest of the signed-in session, even if the listener
switches accounts and returns. Live streams are unsupported and do not
determine eligibility for later tracks. Signing out and back in lets Kaset
check again. Play history reports continue independently.

Session expiry revokes account audio before the authentication service returns,
even with no window open. Entering Guest Mode also revokes account audio but
keeps the account selection. When verification ends, Kaset cancels pending
stream requests for settings above Low. It checks for cancellation before requesting
the file index. If the current track requires the account, Kaset removes both
items and stops any incoming crossfade. If only the next track requires the
account, Kaset replaces it while the guest track keeps playing. If the gapless
player advances before Kaset receives the end notification, Kaset captures the
new item's queue entry and position before removing the audio. Recovery uses
that entry only if it still matches the next entry in the queue.

During an account switch or after session expiry, active playback resumes as
a guest at the current position. Kaset replaces an existing signed-in music
WebView with a cookie-free one. If native recovery fails, the player can
create that WebView even with no window open. Opening a window attaches it
without restarting the track. Verification reloads the playing track at its
current position even with the main window closed. A paused track waits for
Play.

Entering Guest Mode clears the personal queue and any gapless successor
before they can be saved under guest ownership. It also stops video and
cancels pending YouTube video URL requests. Leaving Guest Mode reloads active
playback under the selected account and keeps paused tracks paused, even
when returning to an already verified account. Explicit sign-out clears
both players, the saved queue, the saved profile and pending video requests.

At startup, after sign-in and after session expiry, playback stays cookie-free until Kaset
confirms the selected profile. Restoring cookies alone does not confirm a
saved Brand account. If account discovery fails after login, the sidebar keeps
the retry button available after the error message disappears. When the
server confirms the primary profile is selected, WebKit can use the signed-in
store even if the profile has no sign-in URL. Native account audio still
requires profile verification.
A paused video switches stores immediately but waits for
Play to load media at the saved position, including any seek while paused.
Late samples from the previous page cannot overwrite a deferred seek.
Failed cleanup selects a cookie-free store while a personal queue stays
personal during reauthentication.

The signed-in player protects each stream address with two challenges: a
ciphered signature and an `n` parameter, both transformed by functions inside
YouTube’s player script. Kaset solves them with the solver that yt-dlp
publishes as [yt-dlp/ejs](https://github.com/yt-dlp/ejs), version 0.9.0. Its
two JavaScript files are vendored unchanged in `Sources/MusicStream/Resources`
under the Unlicense, with the MIT and ISC notices of the parser and generator
they bundle. The release checksums are
`e6fe4b2737342acc9d89fa5f92d396327f70e4eb440502559dd10698db4eeb92` for
`yt.solver.lib.min.js` and
`0d53402acfb7633a0cef0f7721a4c6afcaf535e69b9929b3735cd91d86b4d304` for
`yt.solver.core.min.js`. The solver extracts the two functions from the player
script that Kaset already downloads for the signature timestamp. Both run in
JavaScriptCore contexts that have no bridge to the app, the network or the
file system. Extraction takes about two seconds and happens once for each
player version in an app run, on the first response that offers the stream, so
only Premium accounts pay for it. Solving a track then takes milliseconds.

The 256 kbps stream is offered only as a file, and AVFoundation doubles the
length of these files as described above. Kaset therefore requests the file’s
segment index, which is its first kilobyte or so, and gives AVFoundation an
HLS playlist of byte ranges over the same file as a `data:` URL. A failed
index request, which is also how a wrongly solved address shows itself, plays
the guest stream.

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
for native playback before handing it to WebKit. Explicit podcast playback and
the equalizer use WebKit. Music videos play natively when they can
([ADR-0066](0066-native-music-video.md)). Native playback has its own AirPlay picker
([ADR-0062](0062-native-airplay.md)).
The regular YouTube player is unchanged.

## Consequences

YouTube can link the guest requests of one app run through the visitor ID, and
associates the play reports and Premium stream requests with the account. The
first native track of an app run starts two to four seconds later for a Premium
account while the solver reads the player script. The loaded solver holds
about 30 MB, after a brief peak near 200 MB. A new player script that the
vendored solver cannot read returns Premium accounts to the guest bitrate
until the solver is updated. For accounts without Premium, Kaset makes an extra
player request per track until the first ad response in each session. A report
that fails is not retried, so that play is missing from the history. The
player script is about three megabytes. Web extensions cannot affect the
native stream. YouTube can change stream availability independently of the
installed app.

Run `swift run api-explorer audio-probe dQw4w9WgXcQ` to exercise muted guest
playback and seeking, and `audio-probe-account <videoId>` for the 256 kbps
stream of the signed-in account. Both print the length AVFoundation reports. Use
`swift run api-explorer play-report-probe <videoId>` to check the signed-in
reporting addresses without reporting a play, and `play-report-send` with
`--confirm-history-write` to report one, which changes the account’s history. The offline tests use temporary
silent WAV files and the real AVFoundation player to cover playback and queue
transitions.
