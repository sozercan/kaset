# Now Playing Text File

Kaset can keep a plain text file updated with the track that is playing, so a streaming or
recording tool can display it. The feature was added for OBS **Text** sources, which can read their
content from a file.

## Setup

1. Open **Settings → Music → Now Playing Text File**.
2. Turn on **Write Now Playing to a Text File**.
3. Choose **Choose File…** and pick where the file should live, for example
   `~/Documents/now-playing.txt`. Kaset creates the file if it does not exist.
4. Optionally edit the **Template** and check the **Preview** row above the footer.
5. In OBS, add a **Text** source, enable **Read from file**, and select the same file.

Kaset writes the file whenever the track, playback state, or template changes, and only rewrites it
when the text actually differs.

## Templates

The template is written verbatim, with these placeholders replaced:

| Placeholder | Value |
|-------------|-------|
| `{title}` | Track title |
| `{artist}` | Comma-separated artist names |
| `{album}` | Album title, empty for singles and radio |
| `{duration}` | Track length as `m:ss` or `h:mm:ss` |
| `{state}` | Playing, Paused, Buffering, Loading, or Stopped |
| `{source}` | Music |
| `{url}` | YouTube Music watch URL |

Examples:

- `{artist} - {title}` (the default)
- `{title}` for a minimal lower third
- `{artist}\n{title}` for two lines

Unknown placeholders are left as typed, so a template can keep literal braces. Placeholders are
only expanded in the template itself: track metadata that happens to look like `{title}` or `\n` is
written exactly as it appears.

## Behavior

- **Clear the file when playback stops** (on by default) writes an empty file when nothing is
  playing or the track finishes, which removes a stale track from the overlay. Turn it off to keep
  the last track on screen; while the player is idle or finished, the file is left untouched.
- Nonempty output is padded with one space at each end, so `{title}` with the title `Song` writes
  ` Song `. Scrolling overlays that loop the text then keep a gap between passes instead of running
  the last word into the first. Empty output stays empty, with no padding. The template is otherwise
  not trimmed or wrapped, so newlines and spacing are yours to control.
- The write is best effort. If the file cannot be written, the Settings pane shows the error and the
  app keeps playing.
- The destination is remembered as a security-scoped bookmark, so the setting survives relaunch under
  the App Sandbox. If the file is moved or deleted, choose it again.
