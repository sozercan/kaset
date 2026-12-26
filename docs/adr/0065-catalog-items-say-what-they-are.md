# ADR-0065: Catalog items say what they are

## Status

Accepted. Amends ADR-0018, ADR-0019, ADR-0028, and ADR-0049.

## Context

Several music types described more than one thing, and the code recovered the difference from ID prefixes, English
titles, or placeholder text. Albums, uploads, and mood tiles were all playlists. An artist's name was wrapped in an
artist with an invented ID. A song that was only a video ID had the title "Loading...". A song also carried the
account's like, library, and playlist-row facts, so equality had to skip fields.

These guesses produced wrong data: a playlist's name was saved and scrobbled as an album, an unresolved title could
block a scrobble batch, and duplicate playlist rows were dropped.

## Decision

- **Collections.** `TrackCollection` is a playlist, an album, or the uploads list. The parser decides which.
- **Links.** A tile that opens a page is a `BrowseLink`. Everything Kaset can open is one `MusicDestination`.
- **IDs.** `PlaylistID`, `AlbumID`, and `ChannelID` normalise their spelling once. `BrowseTarget` turns a server ID
  and page type into a typed ID.
- **Unknown is not text.** A title that has not been fetched is nil. Only views show placeholder text, and nothing
  sends a song without a title to a scrobbling service.
- **Credits.** A `Credit` is plain text, a linked artist, or a podcast show. Only a linked credit can be opened.
- **Releases.** `Album.kind` is album, single, EP, or audiobook, and is unknown when the server does not say.
- **Shelves.** A shelf keeps the server's title, order, and link. Artist pages no longer sort shelves into fixed
  groups.
- **Account facts.** `SongLikeStatusManager` is the only store of likes, library state, and feedback tokens. `Song`
  has none of them and uses synthesised equality.
- **Playlist rows.** `PlaylistEntry` is one row. Removing or refining acts on rows, so the same song can appear more
  than once.
- **Loaded content.** `Loadable` holds its value in the loaded cases, so a view cannot be loaded with nothing to
  show.
- **Labels.** The `MusicCatalog` target decides which kind a label, link, or video type names. The app and the API
  explorer share it, so the explorer reports what the app really handles.

Saved favorites, pins, and sessions from older versions still decode.

## Consequences

- Artist pages show shelves in YouTube Music's order and with its titles.
- "See all" is hidden when a playlist shelf links back to an artist page.
- A restored song shows its like only after its metadata has been fetched.
