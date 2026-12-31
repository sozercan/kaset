# URL Scheme and YouTube Links

Kaset supports deep links for opening content directly from other apps, scripts, or the command line. There are two URL families:

- `kaset://...` custom-scheme links for YouTube Music content
- Regular YouTube watch links (`youtube.com/watch` and `youtu.be`) routed into the YouTube source

## YouTube Music Custom Scheme

### Play a Song

Play a song by its YouTube Music video ID:

```bash
open "kaset://play?v=VIDEO_ID"
```

### Open Music Content

`URLHandler` can parse these custom-scheme routes:

| URL | Parsed content |
|-----|----------------|
| `kaset://play?v=VIDEO_ID` | Song playback through YouTube Music |
| `kaset://playlist?list=PLAYLIST_ID` | Music playlist |
| `kaset://album?id=ALBUM_ID` | Music album |
| `kaset://artist?id=CHANNEL_OR_LIBRARY_ARTIST_ID` | Music artist |

These routes apply to web links too, including links wrapped in `kaset://open`. Song links start playback. Album and artist links open that page in the current YouTube Music tab, the same as following a link inside Kaset, so Back returns to where you were. If the current tab can't show the page, such as a tab that needs sign-in, Kaset opens it from Home. Both switch Kaset to the YouTube Music source and close the full-screen player. They need App Mode to include YouTube Music: when App Mode is set to **YouTube Only**, Kaset ignores song, playlist, album, and artist links. Album IDs must start with `MPRE` or `OLAK`, and artist IDs with `UC` or `MPLAUC`; other IDs are ignored.

A playlist link whose ID starts with `OLAK` opens the album page, because YouTube Music shares albums as `https://music.youtube.com/playlist?list=OLAK5uy_…`.

Opening a supported album or artist link brings the main window forward, restoring it if minimized. Opening the same page again does not add another Back step. Reading player or queue information through AppleScript leaves the window alone.

> Other playlist links are parsed but don't open anything yet.

### Open a Web Link

`kaset://open?url=URL` takes a percent-encoded `http` or `https` link and routes it exactly as if Kaset had received the link itself, using the YouTube Music and YouTube rules below. The [Open in Kaset](browser-extension.md) browser extension uses this route, because a browser hands a custom-scheme link to Kaset without needing `open -a Kaset`.

```bash
open "kaset://open?url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3DVIDEO_ID"
```

Links that aren't `http` or `https`, including nested `kaset://` links, are ignored.

## YouTube Music Web Links

Kaset also recognizes common `music.youtube.com` URLs:

| URL | Parsed content |
|-----|----------------|
| `https://music.youtube.com/watch?v=VIDEO_ID` | Song playback through YouTube Music |
| `https://music.youtube.com/playlist?list=PLAYLIST_ID` | Music playlist |
| `https://music.youtube.com/playlist?list=OLAK...` | Music album |
| `https://music.youtube.com/browse/MPRE...` / `OLAK...` | Music album |
| `https://music.youtube.com/channel/UC...` | Music artist |
| `https://music.youtube.com/browse/MPLAUC...` | Library artist |

## Regular YouTube Links

Regular YouTube watch links switch Kaset to the YouTube source and open the video's watch page in the main window when they are delivered to Kaset. From Terminal, target the app explicitly so macOS does not hand the HTTPS URL to the default browser:

```bash
open -a Kaset "https://www.youtube.com/watch?v=VIDEO_ID"
open -a Kaset "https://youtu.be/VIDEO_ID"
```

YouTube links can specify a start time in seconds (`?t=90` or `?start=90`) or with units (`?t=1m30s`). This also works through Open in Kaset when the link includes a timestamp.

```bash
open -a Kaset "https://youtu.be/VIDEO_ID?t=90"
```

Recognized hosts are `youtube.com`, `www.youtube.com`, `m.youtube.com`, and `youtu.be`. Non-watch YouTube pages are ignored by the URL handler.

## Usage Examples

### From Terminal

```bash
# Play a YouTube Music song
open "kaset://play?v=VIDEO_ID"

# Open an album or artist page
open "kaset://album?id=ALBUM_ID"
open "kaset://artist?id=CHANNEL_ID"

# Open a regular YouTube video in YouTube mode
open -a Kaset "https://www.youtube.com/watch?v=VIDEO_ID"
```

### From AppleScript

```applescript
tell application "Kaset" to open location "kaset://artist?id=CHANNEL_ID"
do shell script "open 'kaset://play?v=VIDEO_ID'"
do shell script "open -a Kaset 'https://youtu.be/VIDEO_ID'"
```

### From Shortcuts

Use the "Open URLs" action with `kaset://play?v=VIDEO_ID`. For regular YouTube HTTPS links, use a "Run Shell Script" action with `open -a Kaset "https://youtu.be/VIDEO_ID"` so the link is sent to Kaset instead of the default browser.

## See Also

- [Open in Kaset](browser-extension.md) — Browser extension for Chrome and Safari
- [YouTube Mode](youtube.md) — Regular YouTube source architecture and playback behavior
- [Playback System](playback.md) — YouTube Music WebView playback
- [AppleScript Support](applescript.md) — Automate playback with scripts, Raycast, Alfred, and Shortcuts
