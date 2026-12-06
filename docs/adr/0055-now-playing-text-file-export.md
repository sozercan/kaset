# ADR-0055: Now playing text file export

## Status

Accepted

## Context

Kaset publishes the current track to the system Now Playing widget, but streamers and recording
users want the track inside their overlay. OBS reads a Text source from a file, so a small text file
that tracks playback is enough, and it works for any tool that can watch a file.

The app is sandboxed. Writing outside the container needs a user-selected location and, to survive
relaunch, a security-scoped bookmark, which the app already uses for local extensions.

## Decision

- `NowPlayingTextExportService` observes `PlayerService.currentTrack` and `PlayerService.state` with
  `withObservationTracking`, the same pattern `NowPlayingManager` and `ScrobblingCoordinator` use,
  and rewrites the file on change.
- `NowPlayingTextTemplate` renders a user template with `{title}`, `{artist}`, `{album}`,
  `{duration}`, `{state}`, `{source}`, and `{url}`. Unknown placeholders are preserved, a literal
  `\n` becomes a newline, and an empty template falls back to `{artist} - {title}`.
- The destination is stored as a security-scoped bookmark in `SettingsManager`, resolved and
  refreshed on each write when stale. The location is chosen with `NSSavePanel`.
- Writes are skipped when the rendered text equals the last written text, so a paused player does
  not rewrite the file on every observation callback.
- `Clear the file when playback stops` defaults to on, writing an empty file so an overlay does not
  show a stale track. Turning it off keeps the last track.
- Rendered text is padded with one leading and one trailing space. OBS text sources that scroll or
  wrap run the last word of one pass into the first word of the next without it.
- Choosing a destination creates the file when it does not exist, because the security-scoped
  bookmark is only usable against an existing item; bookmarking a path that does not exist yet
  produced a bookmark that never resolved. If the file is deleted after it was chosen, the bookmark
  can no longer resolve, so the settings pane reports the failure and the file has to be chosen again.
- Export is off by default and is configured in **Settings → Music → Now Playing Text File**, with a
  live preview.

## Consequences

- The feature only covers YouTube Music playback. Regular YouTube videos are not exported, because
  the overlay use case is music and the video path has its own Now Playing ownership.
- Failure to write is surfaced in the settings pane and logged; playback is never blocked by an I/O
  error.
- The template is intentionally literal. Adding conditionals or formatting escapes would turn it
  into a small language, so anything richer should be a separate decision.
