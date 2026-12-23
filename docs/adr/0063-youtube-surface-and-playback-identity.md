# ADR-0063: YouTube surface host and playback identity

## Status

Accepted

## Context

The regular YouTube player has one extracted video surface. Kaset tracked it as `none`, `inline` or
`floating`, and tracked what it was playing as a `YouTubeVideo`, the model of a feed card.

`inline` did not say which page held the surface. Pages, the Shorts pager and the window controller
filled the gap with a settable "active inline video", one-shot pop-in and skip navigation requests, a
"pause in place" flag, a "return inline on exit" state and expected video IDs on the surface view. The
gaps between them were bugs:

- A Short popped out before leaving Shorts docked back into a page that was no longer there. Audio
  continued without a picture.
- A pop-in request made while Music was on screen was set before the YouTube view existed to observe
  it. Pressing the button again set the same value, so it stayed dead.
- Next from the media keys in Shorts pushed a normal watch page over the pager.

A feed card needs a title, but the player often knows only an ID and learns the rest later. A linked
video therefore kept an invented title in Now Playing, a page that moved to another video kept the
previous channel, and a stale LIVE badge on a card was copied into playback for the whole session.

## Decision

**Playback identity.** `YouTubeVideoPlayback.video` is a `YouTubePlayingVideo`: a video ID and optional
details. It fills in from the card it was opened from, the player page's title and the watch page's
`next` response. When the page moves to another video, the details of the previous one are dropped.
Whether playback is live comes only from the player's reports, through `YouTubePlayerService.isLive`.
`YouTubeVideo` stays the feed card. Watch routes carry a `YouTubePlayingVideo`, so a link opens by ID.

**Surface host.** `YouTubeStage` holds two facts:

- `surface`: `none`, `docked(host)`, `parked(host)`, `floating` or `fullView`. A host is
  `watchPage(videoId:)` or `shorts(videoId:)`. `parked` is a watch page's video while Music is on
  screen. `fullView` is full screen entered from a page, which docks again on exit. A floating window
  that goes full screen stays `floating`.
- `page`: the page on screen that can hold the surface, either a watch page or the Shorts pager with
  its lineup. Pages report when they appear and disappear.

Docking always resolves a host: the page on screen if it can show the video, otherwise a watch page for
it. When the current video changes while docked or parked, the host is resolved again.

Navigation follows the surface. `YouTubeContentView` pushes the watch page the surface belongs to
unless it is already on top of the stack, and checks once when it mounts. No request has to be consumed.
The YouTube navigation path is a typed `[YouTubeRoute]` so the top page can be read.

Only the watch page on top of the stack starts playback. A surface view attaches the web view only
while the surface belongs to its slot.

In the Shorts pager, Next and Previous move through the pager's lineup, and the pager scrolls to the
Short that is docked in it.

`YouTubePlayerService.watchRequest` stays: it is a link waiting for the YouTube view to exist, not a
second description of the surface.

## Consequences

### Positive

- There is no inline surface without a page. Popping in works from any page and from Music.
- Pop-in, Next, links and a page that moves to another video all reach a page the same way.
- The full view and pause-in-place flags, the request/consume pairs and the expected video IDs are gone.

### Negative

- A watch page whose player moves to another video now navigates to that video instead of showing the
  old page with a play button.
- A link to the Short that is already playing in the pager stays in the pager instead of opening a
  watch page.
- Next at the last Short does nothing until the pager loads more.

### Neutral

- The window controller still keeps the page video's screen frame while entering full view, and still
  waits 250 ms for the web view to move before it toggles full screen.
