# ADR-0064: One playing item, its kind, and one play at a time

## Status

Accepted. Amends ADR-0018, ADR-0046, ADR-0057, and ADR-0058.

## Context

The player described what is playing in three independent fields: a song, an artist-page episode, and a queue
entry ID. Each reader combined them again, and some combinations had no answer. After a podcast episode was
played while a queue was loaded, Next was enabled but did nothing. The current song was also a copy of its queue
row, so metadata that reached the row did not reach the player bar.

"Is an episode" meant "was started from an artist page". Episodes started from Podcasts or Search were treated
as songs: they were scrobbled with the show as artist and used native audio, although podcasts are documented to
play through WebKit. ADR-0018 kept artist-page episodes apart because it took them for channel videos. YouTube
Music labels both the same way: every row of the shelf has the type `MUSIC_VIDEO_TYPE_PODCAST_EPISODE`.

Listens were inferred from metadata and progress. The same song twice in a row was added up as one listen.

## Decision

### One playing item

`PlayerService.nowPlaying` is nil, a queue entry (`queued`), or an item outside the queue (`standalone`). The
current song is read from the queue entry, so there is one copy. Every item has an entry ID. If the playing entry
is removed from the queue it becomes standalone under the same ID, and if a queue that contains the ID is
restored it becomes queued again.

Next from a standalone item plays the queue's current entry if it has not been started, and the entry after it
otherwise. The queue remembers which, so a song queued while something else plays, or left behind when the
playing entry is removed, is not skipped. Play Next during a standalone item puts a song ahead of an entry that is
still waiting. With no queue, Next starts a radio from a song and is disabled for an episode. Previous is disabled for a live stream.

### The item says what it is

`Song.musicVideoType` and `Song.isLive` say whether an item is a song, an episode, or a live stream, and are saved
with the session. Wherever they were started:

- Episodes and live streams play through WebKit.
- An episode is not scrobbled or announced as a song. A mix published as an episode still scrobbles its tracks.
- A live stream restores and reloads without a position.
- An item whose kind is learned while native audio plays it moves to WebKit.

Playing an episode from an artist page still replaces the queue.

A web page is only given the next entry in advance if that entry would also play through WebKit, and native audio
only prepares an entry that would also play natively.

### One play at a time

`PlayerService.playID` changes when transport starts an item, restarts it, or leaves the ended state. Reloads,
fallbacks, and switches between the audio and video recordings keep it. Scrobbling and native play reports count
per play ID. A native report stays open across native reloads, waits while WebKit plays part of the
same play, and is retried only if it could not be opened. Seeking back within one play is still counted by its playback history.

Track notifications keep comparing songs, because repeating a song is not news.

## Consequences

- Podcast episodes started from Podcasts or Search lose native audio features such as crossfade.
- A saved session from an older version restores episodes as songs until their metadata is fetched.
