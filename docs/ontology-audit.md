# Ontology audit

> **Status, 2026-12-23.** The findings below were fixed after the audit, except the ones in
> [What remains](#what-remains). The rest of this document describes the code at `894b3748`, so its file names and
> line numbers are historical. See ADR-0062 to ADR-0065 for the resulting model.

## What remains

- **19, the Google user behind the channels:** partly fixed. Owners are proven by email. Using the user half of
  `DATASYNC_ID` needs evidence that it is stable across sign-out and differs between Google users. The suspected
  identity-switch defect is open.
- **15, an audio/video pair:** the two fields stay, as ADR-0057 decided. The suspected defect is fixed: a page is no
  longer told to play the recording it has already loaded.
- **24 and 25, video surfaces:** the source frame, the 250 ms delay, and the window's fullscreen phase stay. AppKit
  and WebKit need them.
- **27, a posted comment:** the response to `create_comment` was not captured, because that needs a write to a real
  account.
- **29:** Shorts shelves in YouTube search are still not shown. A YouTube Mix plays its first video but not the rest of
  its lineup. YouTube refuses to show a Mix as a playlist page, which is where Kaset used to send it.

## Corrections

- **2 and 9:** the Explore page's buttons did not open as playlists. They have no header, so they fell back to the
  title "Charts" and an English filter removed them. That hid the defect.
- **8:** confirmed. Observation does not notify when the old and new values are equal, so a title that arrived for
  the same video ID updated nothing.
- **12:** the "Latest episodes" shelf holds podcast episodes, not channel videos as ADR-0018 said.

## The audit

Audited at `894b3748`. This lists code that exists only because the model is wrong about what something
is: its kind, its identity, its possible states, or who owns a fact. If the concept were modelled
correctly, the listed sites would be deleted, not moved.

**How to read it**

- File names are unique in the repository unless a path is given.
- Defect labels: **Confirmed** means the code path was read twice, independently. **Traced** means one
  auditor followed it. **Suspected** means it depends on something not checked, usually a server response.
- Nothing was built, run or probed. No defect here has been reproduced in the running app.
- Reconciling WebKit playback, the eventually consistent Library and the cookie stores is necessary work
  and is not listed. See [Looked like one, isn't](#looked-like-one-isnt).

## Summary

| # | Missing or wrong concept | Severity | Live defect |
|---|---|---|---|
| 1 | A track collection has a kind | High | Confirmed |
| 2 | A mood tile is a link, not a playlist | Medium | Suspected |
| 3 | IDs have types and one canonical spelling | High | Confirmed |
| 4 | A reference is not a loaded entity | High | Confirmed |
| 5 | A credit is not an artist | High | Traced |
| 6 | Account facts are not song facts | High | Confirmed |
| 7 | A playlist row is not a song | High | Confirmed |
| 8 | Same recording is not same value | Medium | Suspected |
| 9 | A shelf owns its kind and its link | Medium | Confirmed |
| 10 | A release has a kind | Medium | Traced |
| 11 | "Now playing" is one thing | High | Confirmed |
| 12 | A playable item has a kind | Medium | Confirmed |
| 13 | A play is an occurrence | Medium | Confirmed |
| 14 | A load has one output | Low | None found |
| 15 | An audio/video pair is one relation | Low | Suspected |
| 16 | An empty queue is not "delete the session" | Low | None found |
| 17 | The acting principal | High | Confirmed |
| 18 | "Unresolved" is not "primary" | High | Confirmed in the client |
| 19 | The Google user behind the channels | Medium | Suspected |
| 20 | Which cookies playback may use | Medium | None found |
| 21 | Pins and local searches belong to someone | Medium | Confirmed |
| 22 | Auth phase, and why it is signed out | Medium | None found |
| 23 | An extension has a source and an approval | Medium | Confirmed |
| 24 | A video surface has a host | High | Confirmed |
| 25 | The playing video is not a feed card | High | Confirmed |
| 26 | An unknown rating is not "no rating" | Medium | Confirmed |
| 27 | A posted comment has an identity | Medium | Confirmed |
| 28 | YouTube facts read from English words | Medium | Suspected |
| 29 | Shorts, live, mixes and system playlists | Medium | Traced |
| 30 | A closed set of destinations | High | Confirmed |
| 31 | Smaller ones | Low | Mixed |

---

## Catalog

### 1. A track collection has a kind

**Model says:** everything with tracks is a `Playlist`. **Reality:** album, playlist, uploads, Liked
Music and radio are different things with different actions. The parser knows which it has
(`MusicItemParser.swift:29-43`) and the type forgets.

**Root:** `Playlist.swift:16-18` (`isAlbum` by ID prefix), `Playlist.swift:14`, `Playlist.swift:88-89`

**Sites**

- Album to Playlist, three converters that each lose different data: `ItemContextMenu.swift:11-23`,
  `NowPlayingLinks.swift:49-59`, `SidebarPinnedItem.swift:54-68`
- Callers of `detailPlaylist()`: `ItemContextMenu.swift:101`, `SongContextMenu.swift:104`,
  `FavoritesSection.swift:60`, `HomeSectionsPage.swift:160`, `SearchView.swift:123`,
  `ArtistDetailView.swift:100`, `ArtistDiscographyView.swift:15`, `LibraryItem.swift:67`,
  `PlayerBarNowPlaying.swift:209`
- Playlist back to Album: `SidebarPinnedItem.swift:82-103`, `PlaylistDetailView.swift:123-133`,
  `PlaylistDetailHeader.swift:187`
- Typed `Playlist` but meaning album: `NowPlayingLinks.swift:11,16,38,46`,
  `PlayerBarNowPlaying.swift:136-137,214-215`, `PlayerBarNavigationAction.swift:5,12,24-32`,
  `MusicFeedView.swift:64-65`, `MusicDetail.swift:73-74`
- Branches on `isAlbum`: `PlaylistDetailView.swift:161,163,174,177,185,198`,
  `PlaylistDetailHeader.swift:68,74,92,97-98,107,151,186-191`, `PlaylistTrackRow.swift:7,39,64`,
  `LegacyFallbackViews.swift:125`, `SidebarPinnedItem.swift:84`
- `libraryTargetId`, an album fact, carried on playlists: `Playlist.swift:58,93-95`,
  `PlaylistDetailComposer.swift:19,40,79`, `PlaylistParser.swift:24,131-137`
- Album playback through the playlist call: `AlbumPlaybackActions.swift:24,47`
- Uploads by magic ID: `Playlist.swift:4,20-22,30,34`, `SidebarPinnedItem.swift:83`,
  `LibraryItem.swift:6,14,33,58,77`, `PlaylistDetailHeader.swift:90,107`,
  `PlaylistDetailView.swift:163`, `AppIntentsBridge.swift:32`
- Liked Music and special lists by ID: `LikedMusicPlaylist.swift:4-23`, `Playlist.swift:24-35`,
  `PlaylistDetailViewModel.swift:55-57,182,195,221`, `AppIntentsBridge.swift:168,188`,
  `ItemContextMenu.swift:140`, `PlaylistDetailHeader.swift:144`
- Radio by ID, the same test written twice: `PlaylistPlaybackActions.swift:28,39,54-56`,
  `PlaylistDetailViewModel.swift:233`
- An artist's "See all songs" page built as a fake playlist: `ArtistShelfHeader.swift:26-34`

**Live defect, Confirmed:** play a track with no album from an ordinary playlist called "Road trip".
`PlaylistDetailView.swift:217` passes `fallbackAlbum(detail)` without checking `isAlbum`, so
`QueueSongMetadata.swift:39` sets the track's album to "Road trip". Enrichment keeps it
(`QueueSongMetadata.swift:211`), and it reaches scrobbles (`TrackPlay.swift:133`).

**Fix shape:** a `TrackCollection` enum (`album(Album)`, `playlist`, `uploads`, `likedMusic`, `radio`)
set by the parser and carried by the detail type. The converters, `fallbackAlbum` and prefix checks go.
The view branches become cases.

### 2. A mood tile is a link, not a playlist

**Model says:** a navigation button is a `Playlist` whose ID is `browseId_params` and whose
`description` is a hex colour. **Reality:** it is a link to a browse page. ADR-0003 says mood categories
are "not playlists". ADR-0049 only requires the parameters to be part of the card's identity.

**Root:** `HomeResponseParser.swift:88-102`; `HomeSection.swift:17-21` has no link case

**Sites:** `MoodCategory.swift:33-53` (splits the joined ID), `MoodCategory.swift:56-63`,
`Playlist.swift:13,57`, `NavigationDestinationsModifier.swift:47-54`, `ItemContextMenu.swift:57-60`,
`SongActionsHelper.swift:35-37`, `HomeItemCardArt.swift:306` (reads the colour out of `description`),
`HomeSectionsPage.swift:51-57`, `CuratedSongFinder.swift:50-67,103-105`

**Live defect, Suspected:** a button outside `FEmusic_moods_and_genres` becomes an ordinary playlist and
opens a playlist page with a page ID. Whether the server sends such buttons was not checked.

**Fix shape:** `HomeSectionItem.link(title, color, endpoint)`.

### 3. IDs have types and one canonical spelling

**Model says:** an ID is a `String`. **Reality:** `VLPL…` and `PL…` are one playlist; `MPLAUC…` and
`UC…` are one artist; an album has a browse ID (`MPRE…`) and a Library target (`OLAK…`). `CONTEXT.md`
states these rules under "Library Content Identity", but only Library code applies them.

**Root:** `Playlist.swift:6`, `Artist.swift:10`, `Album.swift:4`

**Sites**

- `VL` stripped or added separately each time: `LibraryContentIdentity.swift:4-6`,
  `LikedMusicPlaylist.swift:18-23`, `YTMusicClient.swift:43-47,249-251`, `YouTubeClient.swift:145-147`,
  `URLHandler.swift:53-54`
- Key normalised by hand at the call site: `LibraryMutationActions.swift:38,80,143-162,168`,
  `LibraryViewModel.swift:13-15,61-65,69-77,88,92,95-113`, `LibraryContentParser.swift:77`,
  `LibraryContentIdentity.swift:12-50`, `SearchResponse.swift:124-139`, `Playlist.swift:28-31`
- Pins with two identities, `contentId` and `identity`: `SidebarPinnedItem.swift:15-27,70-72`,
  `SidebarPinnedItemsManager.swift:31-37,46,52-69,82-104`, `MusicDetail.swift:30-31,76`,
  `Sidebar.swift:56-65`
- Artist aliases: `Artist.swift:26-39`, `PlayerBarNavigationAction.swift:34-37`,
  `YTMusicTransport.swift:138`, `ArtistHeader.swift:32`
- Album ID either form: `LibraryContentIdentity.swift:16-18,37-45,52-76`,
  `LibraryContentParser.swift:80-83`, `LibraryMutationActions.swift:93-121`, `InnerTubeJSON.swift:122-124`
- Prefix lists that disagree about what a playlist is: `SearchContentKind.swift:72` (VL, PL, VM, RD),
  `MusicItemParser.swift:39` and `ArtistParser.swift:144` (VL, PL, RD), `LibraryContentParser.swift:163`
  (VL, PL, sometimes RDCLAK), `PlaylistMenuParser.swift:50` (VL, PL)
- Openable or not, guessed from the ID's shape: `Album.swift:16-18`, `Artist.swift:16-18`,
  `Podcast.swift:11-13`, `ShareService.swift:21,33`, `NowPlayingLinks.swift:16,35,45`,
  `SongContextMenu.swift:90`, `AppIntentsBridge.swift:36,202`, `PlayerBarNavigationAction.swift:26`
- Unknown `/browse/` links called albums: `URLHandler.swift:52-59`
- Normalisation missing: `FavoriteItem.swift:73-81,94-102`, `FavoritesManager.swift:128-161`,
  `FavoritesContextMenu.swift:11`, `AppIntentsBridge.swift:198,219-222`, `ShareService.swift:15`,
  `MusicEntities.swift:84`

**Live defects**

- Confirmed: favorites compare raw IDs. Favorite a playlist seen as `VLPLx`, meet it again as `PLx`, and
  it shows as not favorited and can be added twice.
- Confirmed up to the URL: Share on a Home or Library playlist produces `playlist?list=VLPL…`. Whether
  YouTube accepts that link was not checked. `ShareableTests.swift:12` covers only the `PL` form.
- Latent: `Album.swift:17` rejects any ID containing `-`. The 55 `MPREb_` IDs in the repo contain none,
  and the hyphenated `OLAK` ID in `artist_lofi_girl.json` belongs to a play button, not an album. The
  prefix check already excludes UUIDs, so the hyphen test can simply be removed.

**Fix shape:** `PlaylistID`, `ChannelID` and `AlbumID` value types that normalise on creation and expose
the browse form for requests. The helpers, the second pin identity and the per-caller key sets go.

### 4. A reference is not a loaded entity

**Model says:** a `Song`, `Album`, `Playlist` or `Artist` always has a title. **Reality:** often only the
ID is known. The gap is filled with display text, and later code compares strings to find it. The right
pattern is already next door: `VideoAvailability.unresolved` and `LibraryMembership.unknown`
(`Song.swift:13,16`).

**Root:** `Song.swift:31-33`, `Artist.swift:20-24`

**Sites**

- Songs invented from an ID: `AppServices.swift:180`, `MusicTransport.swift:32`,
  `ScriptCommands.swift:97,120,130`, `MusicEntities.swift:38`; ID used as title:
  `MusicEntities.swift:84,129`
- Fake artist with ID `"unknown"`: `QueueSongMetadata.swift:76,87`, `CurrentTrackLibrary.swift:86`
- Parser defaults, spelled inconsistently: `MusicItemParser.swift:9,76`,
  `HomeResponseParser.swift:12-13,59`, `ArtistParser.swift:67,116,137,163`,
  `SearchResponseParser.swift:106`, `SongMetadataParser.swift:50`, `ArtistHeader.swift:27`,
  `PlaylistHeader.swift:25`, `PlaylistMenuParser.swift:33`, `LibraryContentParser.swift:153`,
  `PodcastParser.swift:83,88,129`
- String detectors: `QueueSongMetadata.swift:161-163,168-169,187-204,209`,
  `CurrentTrackLibrary.swift:85,88`, `SongLikeStatusManager.swift:174-175,197,223-226`,
  `NotificationService.swift:43`, `ArtistDetailViewModel.swift:89`,
  `PlaylistDetailComposer.swift:23-42`, `LibraryContentIdentity.swift:65`,
  `LibraryContentParser.swift:116`, `NowPlayingTracklistProvider.swift:30`,
  `QueueMetadataEnricher.swift:40,53`
- A scrobble with an unknown artist becomes `artist: ""`: `ScrobbleServiceProtocol.swift:18,43`,
  `TrackPlay.swift:132,143`

**Live defects**

- Confirmed: **one play with no artist blocks scrobbling for up to 14 days.** The worker rejects the whole
  batch if any item has an empty artist (`worker/src/index.js:182-186`), `LastFMService.swift:170-171`
  throws, and `ScrobbleQueue.swift:32-54` keeps everything and resends the same first 50 until the item
  passes `maxAge`. How often an artist stays empty was not measured.
- Confirmed: with synced lyrics on and the panel open, `kaset://play?v=…` searches LRCLIB for a song
  titled "Loading..." (`LyricsView.swift:35-40`, `SyncedLyricsService.swift:17-28`). The task is keyed by
  video ID, so it does not rerun when the title arrives, and any synced match is cached for that video.
- Confirmed: detectors know only "Loading...", so a row parsed as "Unknown" keeps that title after the
  real one is fetched (`QueueSongMetadata.swift:192,209`).
- Confirmed: Library keeps an old album title only over `""` or "Unknown Album", but its own parser writes
  "Unknown" (`LibraryContentIdentity.swift:65`, `LibraryContentParser.swift:153`).

**Fix shape:** optional titles, or a `.unresolved(videoId)` state, with fallback text chosen in views.
Only a play with a known artist can become a `ScrobbleTrack`.

### 5. A credit is not an artist

**Model says:** every credit is an `Artist` with an ID. **Reality:** many are plain text, such as playlist
authors, podcast shows and upload labels. Some hold a whole subtitle ("Album", "5M views").

**Root:** `Artist.swift:10`, `Artist.swift:41-45` (`Artist.inline`)

**Sites**

- Invented artists: `MusicItemParser.swift:95-97,113,134,193`, `SearchResponseParser.swift:184,224`,
  `PlaylistHeader.swift:31,44`, `LibraryContentParser.swift:120,187`, `Playlist.swift:52`,
  `Podcast.swift:56`, `SidebarPinnedItem.swift:63`, `ItemContextMenu.swift:19`,
  `NowPlayingLinks.swift:56`, `ArtistShelfHeader.swift:33`
- "Is this one real?": `PlaylistDetailComposer.swift:44-58`, `PlaylistDetailHeader.swift:72`,
  `PlaylistDetailView.swift:161,168`, `PlaylistTrackRow.swift:97,135`, `PlayerBarNowPlaying.swift:207`,
  `NowPlayingLinks.swift:15,27`, `SongContextMenu.swift:89`, `TrackArtistSubtitle.swift:34`,
  `LibraryMutationActions.swift:147`, `SearchResponseParser.swift:216`,
  `QueueSongMetadata.swift:197-204`
- "Album, " stripped by two cleaners that disagree: `QueueSongMetadata.swift:9-27,50,59,72,81-102`,
  `TrackArtistSubtitle.swift:10-36`, called from `PlaylistDetailHeader.swift:66-67` and
  `PlaylistDetailView.swift:161-166`
- Views, media type and labels pulled back out of artist names: `HomeSection.swift:49-146`,
  `HomeItemCard.swift:30,60,71`, `HomeItemCardArt.swift:228,236,261,298`, `SearchResponse.swift:168-173`

**Live defects**

- Traced: a song with no `musicVideoType` whose artist name contains "video" or "views" gets a wide video
  card (`HomeSection.swift:139-146`).
- Traced: a podcast episode drops its show ID, so the player bar's show link searches artists for the
  show's title (`Podcast.swift:51-64`, `NowPlayingLinks.swift:23-28`).

**Fix shape:** `Credit { name, link? }`, with view count and media type as separate parsed fields. The
parser already filters these labels, so both cleaners look dead. Check saved queues before deleting them.

### 6. Account facts are not song facts

**Model says:** a song has a like status, Library membership and feedback tokens. **Reality:** those
describe an account's relation to a video.

**Root:** `Song.swift:15-17`; copied again at `PlayerService.swift:27,36-38`

**Sites**

- Strip before saving or switching: `QueueSongMetadata.swift:228-234`,
  `PersistedPlaybackSession.swift:28-29,64`, `PlaybackSessionStore.swift:201-202`,
  `MusicQueueEditor.swift:196,201`
- Flags that say which half to merge: `QueueSongMetadata.swift:165,174-179,206,218-220`,
  `QueueMetadataEnricher.swift:54`
- Store or embedded copy: `SongLikeStatusManager.swift:66-68,152-158`,
  `PlaybackSessionStore.swift:329-331`, `HomeSection.swift:199-201`
- Fan-out across current track, player fields, queue entry and cache:
  `CurrentTrackLibrary.swift:30-32,46-72,84-92,110-116,157-172,186-209,245-249,300-328`,
  `SessionLifecycle.swift:127,242-247`
- Field-by-field copies that must carry them: `QueueSongMetadata.swift:131-157`,
  `PlaylistPlaybackActions.swift:102-111`, `MusicItemParser.swift:204-212`

**Live defect, Confirmed:** Liked Music rows carry `.like`, and Favorites saves the whole `Song`
(`FavoritesManager.swift:183-187`). Unlike the song and relaunch: the status store is empty, so
`SongLikeStatusManager.swift:67` falls back to the stale copy and the menu offers "Unlike".

**Repeat fixes:** `56f0cdca`, `fefd318f`, `7e1cbb4b`, `3dfcc860`

**Fix shape:** one store keyed by account and video ID, and no account fields on `Song`.

### 7. A playlist row is not a song

**Model says:** `playlistSetVideoId` is a property of a song. **Reality:** it identifies one row, and a
playlist can hold a song twice. ADR-0027 already made this distinction for the queue (`QueueEntry`).

**Root:** `Song.swift:19`

**Sites:** `PlaylistPlaybackActions.swift:78-86,113-118` (`occurrenceIdentity`),
`PlaylistDetailViewModel.swift:10-11,48-52,127-149,219-220`,
`PlaylistDetailView.swift:90-95,164,200`, `LegacyFallbackViews.swift:51`,
`RefinePlaylistSheet.swift:61-62,153-155`, `PlaylistChanges.swift:7-8`,
`QueueSongMetadata.swift:153,181,222`, `HomeSection.swift:203`, `InnerTubeJSON.swift:126-134`,
`MusicItemParser.swift:18`, `ArtistTopSongsSection.swift:52-64`

**Live defects**

- Confirmed: `PlaylistDetailViewModel.swift:219-220` drops any song on a later page whose video ID is
  already loaded. A deliberate duplicate disappears from the page.
- Confirmed: if AI Refine suggests removing the second copy, `PlaylistDetailView.swift:90-95` removes the
  first.

**Fix shape:** `PlaylistEntry { setVideoId, song }` as the element of `PlaylistDetail`.

### 8. Same recording is not same value

**Model says:** songs with one video ID are equal, whatever their title or metadata.

**Root:** `Song.swift:23-29`; same pattern at `FavoriteItem.swift:94-102` and `Podcast.swift:87-95`

**Sites:** `HomeSection.swift:184-205` (hand-written comparison, already missing `videoCounterpartId`),
`HomeItemCard.swift:75-78`, `HomeItemCell.swift:77`, `PlayerBarNowPlaying.swift:87`,
`NotificationService.swift:51`, `TrackPlay.swift:54-58`, `HistoryViewModel.swift:105-109`,
`MusicTransport.swift:38`, `NotificationServiceTests.swift:23-28`

**Live defect, Suspected:** newer Observation macros skip notifying when old and new values are equal. If
that applies to the shipped toolchain, replacing "Loading..." with the real title posts no change.

**Fix shape:** synthesised equality, with `videoId` compared by name where identity is meant. Audit every
`==`, `contains` and `Set<Song>` first.

### 9. A shelf owns its kind and its link

**Model says:** a section is a title plus items, and "See all" links live in a dictionary keyed by the
kind of a shelf's first item. **Reality:** each shelf has its own kind and link.

**Root:** `ArtistDetail.swift:9-11,40`, `HomeSection.swift:3-7`

**Sites**

- Artist page: `ArtistParser.swift:18-20,35,81-97,121-124`, `ArtistShelfItem.swift:11-20`,
  `ArtistDetailView.swift:99,106,113,122-134,143-146`, `ArtistDetail.swift:13-25,28-41`,
  `ShelfMoreEndpoint.swift:3-13`, `NavigationDestinationsModifier.swift:62-67`
- Charts recognised by English title: `ParsingHelpers.swift:10-13`, `HomeResponseParser.swift:46`,
  `HistoryViewModel.swift:107`, `HomeItemShelf.swift:48`, `HomeItemShelfView.swift:8,18,177`,
  `PagedViewModel.swift:116-118`

**Live defects**

- Confirmed: "Featured on" and "Playlists by X" share the key `.playlistsByArtist` and the last one wins
  (`ArtistParser.swift:35`), so both headers open the same list.
- Confirmed in code, assuming YouTube localises titles: Kaset sends the user's language
  (`YTMusicTransport.swift:193`), so outside English singles merge into albums and charts lose their ranks.

**Fix shape:** `kind` and `more` on the section. ADR-0018 and ADR-0049 accept titles as a tiebreaker in
the parser; the view's repeat and the shared key are not covered by them.

### 10. A release has a kind

**Model says:** `Album` has no kind. **Reality:** YouTube labels releases Album, Single, EP or Audiobook,
and the parser discards the label.

**Root:** `Album.swift:3-10`

**Sites:** `SidebarPinnedItem.swift:42,49` (one track means "Single"), `ArtistShelfItem.swift:5,30-36`,
`SearchResponse.swift:32-37,94`, `ContextMenuItem.swift:6,12-41,54-63`,
`ItemContextMenu.swift:55,62,95-104,201-203`, `LibraryContentParser.swift:56,183`

**Live defect, Traced:** favoriting an audiobook stores a plain album, which then reads "Album" and "View
Album". A multi-track single or EP pins as "Album".

**Fix shape:** `Album.kind`, set by the parser. Amends ADR-0018 and ADR-0028.

## Music playback

### 11. "Now playing" is one thing

**Model says:** `currentTrack`, `currentEpisode` and `playingEntryID` are independent. **Reality:**
playback is nothing, a queue entry, a detached song, or an episode. That union already exists, but only
for undo (`MusicQueueEditor.swift:14-18`).

**Root:** `PlayerService.swift:18-19,32`, repeated at `MusicTransport.swift:5-9`

**Sites:** `PlayerService.swift:120-127,142-144`,
`MusicTransport.swift:35-40,63-65,231,234,251-252,287-289,366-371`,
`MusicQueueEditor.swift:89,193-211,240-250`, `PlaybackSessionStore.swift:201-203,288-298`,
`PersistedPlaybackSession.swift:30`, `CurrentTrackLibrary.swift:62-72,157-172,188-209,311-328`,
`MusicQueueLoader.swift:126-131,138,144`

**Live defects**

- Confirmed: with a queue loaded, play an episode from Podcasts or Search. Next is enabled
  (`PlayerControl.swift:42` checks only `currentEpisode`) but does nothing, because
  `MusicTransport.swift:234` returns when no queue entry owns playback.
- Traced: if the first metadata fetch fails on native audio, enrichment later fixes the queue row but not
  the player bar, which keeps "Loading..." (`QueueMetadataEnricher.swift:47-56`).

**Fix shape:** one `NowPlaying` enum, with `currentTrack` derived from it.

### 12. A playable item has a kind

**Model says:** everything playable is a `Song`, and "is an episode" means "was started from an artist
page". **Reality:** songs, podcast episodes and live channel videos differ in routing, scrobbling,
queueing and restore. ADR-0018 chose separate episode types because live streams break queue rules. That
reason covers `isLive`, not ordinary episodes.

**Root:** `PlayerService.swift:19`, `Podcast.swift:51-64`, `ArtistEpisode.swift:3`

**Sites**

- Fake songs: `MusicTransport.swift:42-53`, `PodcastEpisodeList.swift:19`, `PodcastShowView.swift:107`,
  `PodcastsView.swift:78`, `SearchView.swift:129`, `ItemContextMenu.swift:159,165-172`,
  `ContextMenuItem.swift:50`, `SearchResponse.swift:240`
- `currentEpisode` as the kind test: `MusicTransport.swift:64,231,288,367`,
  `MusicOutputRouting.swift:53-55`, `PlayerService.swift:129-131,142-144`,
  `MusicQueueEditor.swift:17,201,228`, `PlayerControl.swift:35,42`, `AppServices.swift:140-142`

**Live defects**

- Confirmed: `docs/playback.md` says podcasts play through WebKit, but `MusicOutputRouting.swift:49-63`
  checks only `currentEpisode`, so episodes from Podcasts or Search are eligible for native audio.
  ADR-0058 says "explicit podcast playback", so the intended scope needs confirming.
- Traced: those episodes are scrobbled as songs with the show as artist
  (`ScrobblingCoordinator.swift:94-114`).
- Traced: quitting during an artist-page episode restores it as a plain song
  (`PlaybackSessionStore.swift:293-296,332`).

**Fix shape:** a kind on the playable item, carried through queue entries and persistence.

### 13. A play is an occurrence

**Model says:** a listen is inferred from metadata and progress jumps. **Reality:** it starts when
transport starts a track, and only transport knows when.

**Root:** `TrackPlay.swift:54-58`; `PlayerService` exposes no occurrence ID

**Sites:** `ScrobblingCoordinator.swift:100-104,133-140`, `PlayerService.swift:29-30,231-234` (a sequence
counter, which ADR-0055 bans), `PlaybackSessionStore.swift:363`, `PlaybackHistory.swift:64-78`,
`NativeMusicPlayback.swift:31,276,297-312`, `MusicTransport.swift:330`,
`NotificationService.swift:13,44,100-104`

**Live defect, Confirmed:** queue a five-minute song twice at the default 50% threshold. Play 80 seconds,
skip to the second copy, play 80 more. The two merge into 160 seconds and one scrobble, though neither
qualified.

**Fix shape:** an occurrence ID created by transport, used by scrobbling, native reporting and
notifications.

### 14. A load has one output

**Model says:** `nativeAudio != nil` means native, and a nil web reason means either "native allowed" or
"web by preference". Having two backends is necessary (ADR-0058); the scattering is not.

**Root:** `PlayerService.swift:16,35`, `MusicWebLoad.swift:8`, `MusicOutputRouting.swift:69-73`

**Sites:** `MusicWebSync.swift:60,75,81-83,87,96,244,247`,
`MusicOutputRouting.swift:26,33,38,56,76,86-90,104`, `MusicTransport.swift:126,316,330-331,352`,
`PlaybackSessionStore.swift:216-227,237`, `NowPlayingManager.swift:154`, `PlayerService.swift:147`,
`PlaybackStatisticsButton.swift:72-73`, `MainWindow.swift:114`

**Related:** `.ended` keeps the end position, so readers keep turning it into 0:
`MusicTransport.swift:103-105,133-135,150,155-157,168,193,358`, `PlaybackSessionStore.swift:243,248`,
`MusicOutputRouting.swift:105-111`, `NativeMusicPlayback.swift:98,115,200,302,325`,
`MusicStartRecovery.swift:36`, `MusicWebSync.swift:91,190`. The player's `.error` state
(`MusicPlaybackState.swift:9-10`) appears never to be set, so `PlayerBarTransport.swift:12` looks
unreachable.

**Fix shape:** `output: .native(…) | .web(reason)` on the load.

### 15. An audio/video pair is one relation

**Model says:** a song has a `videoId` plus either `audioTrackVideoId` or `videoCounterpartId`. Both
describe one pair, seen from opposite ends. ADR-0057 chose this.

**Root:** `Song.swift:20-21`, with overlapping facts at `Song.swift:13-14,39-41`

**Sites:** `MusicTransport.swift:124-138,378,384-386`, `MusicWebSync.swift:156`,
`CurrentTrackLibrary.swift:31,300-309`, `PlaylistPlaybackActions.swift:58-71`,
`PlayerService.swift:27,253-256`, `PlayerPresentation.swift:101`, `ScriptCommands.swift:143,220`,
`SongMetadataParser.swift:13-17`, `Song.swift:98-100`

**Live defect, Suspected:** a queue of a track followed by its own video, with the video window open,
reloads after a timeout.

**Fix shape:** a `Recordings(audio, video)` pair, and the playing one recorded on the load. The auditors
disagreed on whether this is worth changing.

### 16. An empty queue is not "delete the session"

**Model says:** saving an empty queue deletes the saved session. **Reality:** the queue is also empty
after turning Music off, when the session must survive.

**Root:** `PlaybackSessionStore.swift:71-76,300-307`

**Sites:** `PlaybackSessionStore.swift:19,25,77-78,122,149-150,158,163-164,350-351,364`,
`SessionLifecycle.swift:120-123`

**Fix shape:** an explicit "delete saved session" call. Both flags go. `suppressNextEmptyPersistence`
already looks redundant.

## Accounts and stores

### 17. The acting principal

**Model says:** a login generation, a guest flag and a selected account are separate facts. **Reality:**
every request, cache entry, queue and mutation belongs to one principal: nobody, or channel C of Google
user U. Switching channel does not change `accountIdentityGeneration`, so nothing can answer "same
principal as before?"

**Root:** `AuthService.swift:30`, `AccountService.swift:8-10` (`VerificationSource`)

**Sites**

- Principal tokens, each built differently: `YTMusicTransport.swift:5-8,95-98,102,113,116,146-151,211-214`,
  `YouTubeAskClient.swift:44-46,113-138`, `AppServices.swift:43-47,192-199`,
  `YouTubeWatchView.swift:27-35`, `SessionLifecycle.swift:259-263`, `MusicPlaybackIntent.swift:15-18`,
  `CurrentTrackLibrary.swift:17,38-40,75,178-186`, `YouTubeAskBinding.swift`,
  `YouTubeAskAccountBinding.swift`
- Comparing them: `PlayerService.swift:209`, `Sidebar.swift:87,93,102`,
  `QueueSidePanelFooterActions.swift:103,125`, `AddToPlaylistContextMenu.swift:109-110`,
  `ItemContextMenu.swift:183,188,193`, `SongActionsHelper.swift:104,112`,
  `MusicQueueLoader.swift:181,198`
- `VerificationSource` threaded through and turned into Booleans:
  `AccountService.swift:14-16,202,209,213,238,264,277,292,301,304-309,335,362-373,389`,
  `AppServices.swift:88-110`, `PlaybackSessionStore.swift:174,181,189-200`,
  `YouTubePlayerService.swift:155-160`
- Guest passed beside the account: `AccountSelection.swift:98-107`,
  `AccountService.swift:199,252,260,268,281,312,330,349,382`, `FavoritesManager.swift:19-20,44-61`,
  `AuthService.swift:244-247,283-288`
- Different scopes for the same cache question: `AppServices.swift:37,193`,
  `YouTubeAPISession.swift:192-197`, `UserAccount.swift:26-28`
- Queue owner that can only be "guest" or "authenticated": `PersistedPlaybackSession.swift:4-5`

**Live defect, Confirmed:** user A's session expires and a different Google user B signs in from the
reauth sheet. A's queue stays and is saved as B's. Expiry emits no `.signedOut` change
(`AuthService.swift:15-26`), and the owner comparison cannot fire because `AccountScopes.swift:112-118`
already cleared the previous owner.

**Fix shape:** one `Principal` value published by the account layer, plus a verified flag.

### 18. "Unresolved" is not "primary"

**Model says:** `brandId == nil` means the primary channel. **Reality:** nil also means the account list
has not loaded, failed to load, or nobody is signed in. `"primary"` is also the same ID for every Google
user.

**Root:** `UserAccount.swift:18-20,56`, `AccountSelection.swift:40-42`

**Sites:** `YTMusicTransport.swift:125-131,187`, `YouTubeAPISession.swift:112-121,192-197`,
`YouTubeSearchHistoryClient.swift:54-55,59,71,76,95`, `YouTubeClient.swift:9-22`,
`SongLikeStatusManager.swift:36,38,56`, `AccountSelection.swift:11,109,116`, `AuthService.swift:171`,
`LibraryViewModel.swift:48-58`, `PodcastsAvailabilityService.swift:24,68`,
`MainWindowModel.swift:117,137`, `SessionLifecycle.swift:114,118,126,183`, `MainWindow.swift:71-75`,
`Accounts.swift:158` (the API explorer labels every second Google login a Brand Account)

**Live defect, Confirmed in the client:** the saved account is a brand, and the account list fails or takes
over two seconds. The window opens anyway (`MainWindow.swift:64-69,103-105`), and Like is enabled because
`CurrentTrackLibrary.swift:34-36` checks only `hasPersonalAccount`. The like is sent without
`onBehalfOfUser`. Which channel YouTube credits depends on the cookies and was not checked. ADR-0019
accepts failing open for page content, not for writes.

**Repeat fixes, matched by subject:** `795b1150` (Brand account history), `e0bb0150` (favorites per account)

**Fix shape:** `.unresolved | .failed | .selected(Channel)`, and writes require `.selected`.

### 19. The Google user behind the channels

**Model says:** an account list is an optional email plus channels. The person who owns them has no ID, so
Kaset invents an owner UUID and ties it to hashed credentials and email. ADR-0030 chose this.

**Root:** `AccountsListResponse.swift:3-6`, `AccountScopes.swift:195`

**Sites:** `AccountScopes.swift:5-19,44-69,75-83,132-149,151-257`, `AccountSelection.swift:86-89`,
`FavoritesManager.swift:71-126,238-244,254`, `SessionIdentitySwitch.swift:61-66`

**Live defect, Suspected:** when the expected account is primary, a different Google user in the same
cookie jar would pass verification.

**Fix shape:** store the user half of `DATASYNC_ID` as the owner ID. First confirm with a read-only probe
that it is stable across logins; nothing in the repo establishes that.

### 20. Which cookies playback may use

**Model says:** `AuthPhase` answers it. **Reality:** it also depends on whether the channel is verified,
which `AuthPhase` cannot know, so callers pass an incomplete answer and players correct it.

**Root:** `AuthPhase.swift:97-104`, `YouTubePlayerService.swift:64,133`

**Sites:** `PlaybackSessionStore.swift:26,170-186,213-230`,
`YouTubePlayerService.swift:84-90,135,138,147,155-166`, `YouTubeShortsView.swift:76`,
`YouTubeWatchView.swift:193`, `YouTubeContentView.swift:93`,
`YouTubeWatchPlaybackLifecycle.swift:6,10,17,32,43`, `YouTubeWatchPlaybackControlling.swift:5`,
`AppServices.swift:94-98,101-104,109,115-120`

**Fix shape:** one derived `playbackDataStore` value that both players read.

### 21. Pins and local searches belong to someone

**Model says:** sidebar pins and local YouTube searches belong to the app. **Reality:** they hold one
account's private data. Favorites had the same flaw until ADR-0030.

**Root:** `SidebarPinnedItemsManager.swift:12-16`, `YouTubeSearchHistoryStore.swift:6`

**Sites:** `Sidebar.swift:21-31`, `MainWindowModel.swift:151`, `YouTubeSearchViewModel.swift:57-61`

**Live defect, Confirmed for pins, Traced for searches:** pin a private playlist as user A, sign out, sign
in as user B. A's playlist title is in B's sidebar.

**Fix shape:** key both by the principal from issue 17.

### 22. Auth phase, and why it is signed out

**Model says:** `AuthState` has three cases derived from `AuthPhase`. **Reality:** it drops the reason, so
`.loggedOut` includes unreadable storage and failed cleanup, and `needsReauth` covers three situations.

**Root:** `AuthPhase.swift:19-26,72-79`, `AuthState.swift:3-7`

**Sites:** `SessionLifecycle.swift:31-37,46-109`, `YTMusicTransport.swift:141-144`,
`SidebarProfileView.swift:11-14`, `SignInRequiredView.swift:11`, `MainWindow.swift:80,101-102`,
`AuthService.swift:31,51-53,95,259`, `AuthPhase.swift:119`, `LoginSheet.swift:50`,
`KasetApp.swift:72-74,92`

**Related:** `UserAccount.swift:16` stores "selected in the browser session" on the account, although it is
one fact about one fetch: `AccountService.swift:201,260,275,281-282,293-298,305-311`,
`AccountSelection.swift:75`.

**Fix shape:** switch on `AuthPhase` once, and give `.signedOut` a reason.

### 23. An extension has a source and an approval

**Model says:** one struct with optional `catalogID`, `version`, `appStoreSource` and `pendingUpdate`, a
possibly empty path, and independent enabled and approved fields. **Reality:** it is a folder, a GitHub
download or an App Store reference, and its approval is one state.

**Root:** `ManagedExtension.swift:9-17`

**Sites:** `ManagedExtension.swift:20,24`, `ExtensionStore.swift:34,63`,
`ExtensionsManager.swift:9-10,28,48,52,94,119-121,128,130,139,146,167,177-180`,
`ExtensionCatalogUpdater.swift:46,79,109,114`, `ExtensionsSettingsView.swift:35,153,165`

**Live defect, Confirmed:** when an App Store update changes an extension's permissions, Kaset turns it off
(`ExtensionsManager.swift:98-105,176-181`), but `needsReview` excludes App Store copies, so the row says
"Disabled" with no reason.

**Fix shape:** `source: .folder | .github | .appStore` and
`approval: .needsReview | .approved(permissions, enabled)`.

## Regular YouTube

### 24. A video surface has a host

**Model says:** the surface is `none`, `inline` or `floating`. **Reality:** an inline surface belongs to
one watch page or to the Shorts pager, and can be parked while the user is in Music.

**Root:** `YouTubePlayerService.swift:10-14`

**Sites**

- Flags and one-shot requests: `YouTubePlayerService.swift:22-30,65,253-270,279-290,378-380`
- Handling them: `YouTubeContentView.swift:31-44,61-108`, `YouTubeShortsView.swift:69-78,93-102`,
  `YouTubeWatchSurfaceView.swift:7,18-19,33-35`, `YouTubeWatchWebView.swift:57-65`,
  `YouTubeWatchPlaybackLifecycle.swift:36-39,49`, `YouTubeWatchView.swift:154-156,171-186`,
  `AppServices.swift:123,175,177`, `PlaybackWindows.swift:38-43`, `SourceToggleView.swift:70`,
  `KasetCommands.swift:137`
- `activeInlineVideo ?? currentVideo`: `LiveVideoMesh.swift:40`, `DeepColorScope.swift:46,186`
- Full view faked as a pop-out plus flags:
  `YouTubeVideoWindowController.swift:21,23-25,33,45-51,120-133,137-139,167-171,190-193,198-214,232,254-256,267-273`,
  `YouTubeVideoWindowFullscreenIntentState.swift:1-17`, `YouTubeVideoWindowLevelPolicy.swift:20-25`,
  `YouTubePlayerBar.swift:166-189`, `KasetCommands.swift:112-113`

**Live defects, all Confirmed**

- Shorts, pop out, go Home, pop back in: Shorts never clears `activeInlineVideo`, so the video docks into
  a page that is not there. Audio continues with no picture.
- Pop out, go to Home, switch to Music, pop in: the request is set before the YouTube view mounts, and its
  `onChange` has no initial run. Pressing again sets the same value, so the button stays dead.
- Next from media keys during Shorts pushes a normal watch page over the pager.

**Fix shape:** `Surface { none, docked(host), parked(host), floating, fullView(returnTo:) }`, claimed and
released by hosts.

### 25. The playing video is not a feed card

**Model says:** `YouTubeVideo` is a listing row with a required title, and also the thing being played.
**Reality:** the player often knows only an ID, then learns more from the page and from watch-next.

**Root:** `YouTubeVideo.swift:3-20`, held at `YouTubeVideoPlayback.swift:19`

**Sites**

- Invented or patched videos: `AppServices.swift:183`, `YouTubeVideoPlayback.swift:289-307,323-331`,
  `YouTubeWatchPlaybackLifecycle.swift:15-19,47-48,52-60`, `YouTubeWatchView.swift:90-94`,
  `YouTubeWatchMetadataSection.swift:10,15,16`, `YouTubePlayerBarVideoDetails.swift:66-72`,
  `YouTubePlayerService.swift:239-241`
- `isLive` as a permanent trait held in two places: `YouTubeVideo.swift:12`,
  `YouTubeVideoPlayback.swift:26,184,231,297-301,328,331`, `YouTubePlaybackUpdate.swift:13`,
  `LiveVideoMesh.swift:41-42`, `YouTubePlayerBar.swift:141-147`, `YouTubeWatchView.swift:144`

**Live defects**

- Confirmed: a video opened from a link keeps the title "YouTube video" and no channel in Now Playing
  (`AppServices.swift:183`, `NowPlayingManager.swift:148-150`).
- Confirmed: when the page moves to another video, the new title is paired with the previous channel
  (`YouTubeVideoPlayback.swift:323-329`).
- Confirmed: a stale LIVE badge on a card is ORed in and written back, so an ended stream stays "live" for
  the session (`YouTubeVideoPlayback.swift:297-301`).

**Fix shape:** playback holds a video ID plus optional details, and one `isLive` from the player.

### 26. An unknown rating is not "no rating"

**Model says:** rating starts at `.none` and Watch Later at `false`. Those also mean "never asked".

**Root:** `YouTubeVideoOptions.swift:11-12`, `YouTubeRating.swift:3-6`

**Sites:** `YouTubeVideoOptions.swift:38-39,117-149`, `YouTubePlayerBarOptionButtons.swift:78-89`,
`WatchNextParser.swift:18`, `YouTubeCommentsModel.swift:12-13,78-98`,
`YouTubeCommentThread.swift:107-108`

**Live defect, Confirmed:** open a video you already like and the thumb is empty. No YouTube parser reads
`likeStatus`, although the watch-next fixture contains it. `docs/youtube.md` lists this as a known
limitation.

**Fix shape:** an optional rating seeded from watch-next, and one `[commentID: YouTubeRating]`.

### 27. A posted comment has an identity

**Model says:** posting returns nothing, so the app later guesses which server comment is ours from author
and text.

**Root:** `YouTubeClient.swift:124-131`, `YouTubeProtocols.swift:21-22`

**Sites:** `YouTubeCommentsModel.swift:16,18,32-34,106-115,128-139,174-177`,
`YouTubeCommentThread.swift:8,33-36,39-48`, `YouTubeWatchView.swift:129-131`,
`YouTubeWatchCommentsSection.swift:7,28`

**Live defects, Confirmed:** an account with no `@` handle never matches, so its reply can appear twice. A
new top-level comment is not shown at all after posting (`YouTubeCommentsModel.swift:143-149`).

**Fix shape:** return the created comment. Checking that the response contains it needs an approved write
probe.

### 28. YouTube facts read from English words

**Model says:** the word "view", "ago", "subscriber" or "live" identifies a field. **Reality:** requests
carry the user's language (`YouTubeAPISession.swift:127`).

**Root:** `YouTubeItemParser.swift:135-139`

**Sites:** `YouTubeItemParser.swift:69-70,87`, `YouTubeFeedParser.swift:68-70,85-87`,
`YouTubeWatchView.swift:138`

**Live defect, Suspected:** in German and other languages, dates and counts go missing and a translated live
badge reads as not live. Assumes the server translates these strings.

**Fix shape:** position, structure and badge style instead of words, and duration as a number.

### 29. Shorts, live, mixes and system playlists

**Model says:** a Short is a video with a flag, and Liked, Watch Later and mixes are playlist ID strings.

**Root:** `YouTubeVideo.swift:13`, `YouTubeContentView.swift:140,142`

**Sites**

- Shorts filtered or re-detected: `YouTubePlayerService.swift:240,350`, `YouTubeHomeRails.swift:12`,
  `LiveVideoMesh.swift:42`, `YouTubeContentView.swift:76`, `YouTubeShortsView.swift:95`,
  `YouTubeItemParser.swift:93-96,115,140,177-181`, `YouTubeFeedParser.swift:169-171`
- System playlists by ID: `YouTubeAPISession.swift:23`, `YouTubeClient.swift:171`,
  `YouTubeFeedParser.swift:84`, `YouTubeItemParser.swift:76-91`

**Live defect, Traced:** a Short found in search opens in the 16:9 watch page, contrary to
`docs/youtube.md`.

**Fix shape:** an enum feed item and a playlist reference enum.

## Interface

### 30. A closed set of destinations

**Model says:** navigation is any `Hashable`, plus whichever types a stack happens to register.
**Reality:** there is a fixed list of pages.

**Root:** `ContextMenuNavigationButton.swift:3`

**Sites:** `NavigationDestinationsModifier.swift:3-15,23-38`, `LibraryView.swift:26-50,100-107` (a hand
copy of the same registry), `MusicFeedView.swift:61-67`, `PlayerBarNowPlaying.swift:210-217`,
`FullScreenPlayerView.swift:135-138`, `LibraryItem.swift:64-71`, `FavoritesSection.swift:10`,
`ArtistShelfHeader.swift:27-34`, `ItemContextMenu.swift:165-172`

**Live defect, Confirmed:** Library, then an artist, then "See all" on Albums, Singles or Episodes. The link
pushes `ArtistSeeAllDestination` (`ArtistShelfHeader.swift:36`), which only
`NavigationDestinationsModifier.swift:37` registers. Library has its own registry without it, so the link
has no destination. The same page works from Home or Search.

**Related:** paths live in views, so the window signals "go to root" with counters:
`MainWindowModel.swift:37-40,99,171-187`, `PlayerBarNavigationAction.swift:55-78`,
`MainWindow.swift:63,236`, `CommandBarView.swift:17,26,35-38`, `MusicRootStack.swift:8,24`,
`LibraryView.swift:9,72`, `MusicDetail.swift:66`, `SearchView.swift:25-30`.

**Fix shape:** a `MusicDestination` enum with one builder used by every stack.

### 31. Smaller ones

- **Loading state apart from its content.** `.loaded` can hold nothing (`LoadingState.swift:3-9`), so views
  handle "loaded but nil": `ArtistDetailView.swift:17-21`, `PlaylistDetailView.swift:31-36`,
  `LegacyFallbackViews.swift:19-25`, `PlaylistDetailViewModel.swift:75`, `LibraryViewModel.swift:147`,
  `HistoryViewModel.swift:11-16,41-43,74-92`. `PagedViewModel.swift:9-14` already has the right shape.
- **"Last Used" is a rule, not a page.** `SettingsOptions.swift:5,21`. Confirmed: choosing it always opens
  Home, and `SettingsManagerTests.swift:38` pins that.
- **AI shuffle scope has no matching command.** `CommandBarParseResult.swift:29-30,56`,
  `CommandIntentParser.swift:75-76`. Confirmed: "Shuffle my likes" only toggles shuffle.
- **Ask's phase spread over seven fields.** `YouTubeAskViewModel.swift:25-33,57-63,78-79,88-97,114,121-126,133,144-146,163`,
  `YouTubeAskConversation.swift:15,29,87,115-117`, `YouTubeAskPanelView.swift:103-118`. Two command kinds
  share one type: `YouTubeAskOpaqueCommand.swift:3-15`, `YouTubeAskRequestBuilder.swift:26,37-41`.
- **A caption track's `languageCode` sometimes holds a `vssId`.** `YouTubeCaptionTrack.swift:4-9`,
  `YouTubeWatchCommandScripts.swift:90,93,130-135`, `YouTubeMediaOptions.swift:21-25`.
- **Empty and zero mean both "none" and "not known yet".** `YouTubeMediaOptions.swift:11-13`,
  `YouTubePlaybackUpdate.swift:25`, `YouTubeVideoOptions.swift:59-71`,
  `YouTubeVideoPlayback.swift:153-171,184,206,211`, `YouTubeWatchView.swift:142,226`,
  `LiveVideoMesh.swift:73`.
- **Chapters don't know their video or end.** `YouTubeChapter.swift:4,7`,
  `WatchNextParser.swift:26,32-38,45-47,82-84`, `YouTubeVideoOptions.swift:43-46`,
  `YouTubeWatchView.swift:231-236,242-249`, `YouTubeChapterProgress.swift:18,24,40-61`,
  `YouTubeChapterCard.swift:20,57-67`.
- **Search query equality lives in a helper.** `YouTubeSearchHistoryStore.swift:21,27,34-37`,
  `YouTubeSearchViewModel.swift:59,134-135,143,145,155,168,196`, `YouTubeSearchHistoryParser.swift:21`.
- **The API explorer has its own copy of the search classifier.** `SearchAudit.swift:312-370`, against
  `SearchContentKind.swift:14-73`. Confirmed: it has drifted. It accepts only `VL` and `PL` playlists, so
  it can report rows the app handles as unhandled. This matters because the explorer is the required
  evidence for parser changes. A shared target, as `YouTubeAskCore` is, would fix it.

## Looked like one, isn't

- **WebView drift, load tokens, playback intents, document generations** (`MusicWebSync.swift`,
  `MusicStartRecovery.swift`, `WebPlaybackDocumentGeneration.swift`, `YouTubePlaybackIntent.swift`): the
  page is a separate process that can really diverge. ADR-0026, ADR-0027, ADR-0035.
- **`OptimisticOverlay.swift`, pending removals, pending ratings:** the server is eventually consistent.
  ADR-0031.
- **Two cookie stores:** WebKit's jar is live and the archive is durable, with authority assigned
  explicitly. ADR-0037, ADR-0041.
- **The album's `MPRE` and `OLAK` pair:** YouTube's own two IDs. Only storing either one in `Album.id` is
  wrong.
- **One system Now Playing slot shared with WebKit, and "played last" in `PlaybackArbiter.swift`:** media
  keys need both. ADR-0050.
- **Separate music and YouTube models:** deliberate, and no adapters were found between them. ADR-0020.
- **Localised label tables in parsers:** boundary work. Only the duplicate table counts.
- **View, date and subscriber counts kept as text:** display-only.
- **`Localizable.xcstrings` and the `.lproj` mirrors:** a build-tool limit, covered by a parity test.
- **`LegacyFallbackViews.swift`:** OS compatibility.
- **`LibraryMembership`, `VideoAvailability`, `QueueEntry.Source`, `AuthCookieJar.State`, `MusicRoute`:**
  good models worth copying.

## Order of work

1. **Contained fixes that don't need the model change:** the scrobble batch block (4), Library's "See all"
   (30), the playlist-as-album fallback (1), duplicate rows dropped on later pages (7), pin ownership (21).
2. **ID types and an unresolved state (3, 4).** They touch the most sites, are mostly mechanical, and make
   the rest easier.
3. **Collection kind and mood link (1, 2),** then credits and release kind (5, 10).
4. **Account facts out of `Song`, and playlist rows (6, 7),** then synthesised equality (8). Doing 8 first
   would make account changes look like song changes.
5. **Principal and account selection (17, 18),** which also settles 20 and 21.
6. **Now playing, playable kind and occurrence (11, 12, 13)** as one design with an ADR.
7. **YouTube surface host and playback identity (24, 25)** as another.

## Coverage

Six read-only passes: catalog and parsers, music playback, accounts and stores, regular YouTube, music
interface and automation, and everything outside `Sources/Kaset` plus tests and git history. Models,
parsers, services, view models and the main views were read closely.

Not opened, or searched only: most settings, equalizer and Deep Color drawing views; the mini player;
player bar volume, captions and rate controls; the audio engine internals (`ProcessTap.swift`,
`BiquadFilter.swift`); most of `YouTubeAskCore` and the API explorer; `website/`; most test bodies. Git
history was matched by commit subject, with few diffs read.
