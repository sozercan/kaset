# ADR-0052: Customizable player bar controls

## Status

Accepted

## Context

The YouTube Music player bar shows every control at once: like and dislike, the mix tracklist,
AirPlay, shuffle, previous/play/next, repeat, volume, lyrics, queue, video, and mini player. The
YouTube player bar does the same with its own set. Some users only want transport and volume, and
asked for a way to hide the rest ([#646](https://github.com/sozercan/kaset/issues/646)).

## Decision

- Right-clicking a player bar's controls opens a **Show in Player Bar** menu with a checkmark toggle
  for each hideable control and a **Show All Controls** reset. The details area keeps its existing
  behavior, including the song context menu in Music.
- Each bar has its own control list, because the bars have different buttons:
  - `PlayerBarControl` for YouTube Music. Previous, play/pause, and next are always shown.
  - `YouTubePlayerBarControl` for YouTube. Play/pause is always shown, and Float on Top stays
    contextual to the detached video window.
- Both conform to `PlayerBarCustomizableControl`, and both bars render the shared
  `PlayerBarCustomizationMenu`.
- `SettingsManager` stores each hidden set separately, under `settings.hiddenPlayerBarControls` and
  `settings.hiddenYouTubePlayerBarControls`. New controls appear by default and unknown stored
  values are dropped on load. **Playback Details** is the exception. Its opt-in is saved under
  `settings.showPlaybackDetails` so existing layouts also start with it hidden. The menu offers
  it only with Native Audio enabled. **Show All Controls** applies to the controls in the menu.
- The trailing options section shrinks to fit its visible buttons, so the timeline takes the freed
  width. When every option is hidden, the section renders as a plain spacer with no menu or
  accessibility element, because an empty control group made the accessibility tree unreadable. The
  details section keeps its fixed width, as it already does for accounts without like and dislike.
- Hiding the Music video button keeps its `⇧⌘V` shortcut working through a hidden button on the bar,
  because the shortcut has no menu command.

## Consequences

- A new player bar control must decide whether it is hideable and, if so, get a case in its bar's
  control list.
- The customization applies to the main player bars, including the YouTube bar in the detached video
  window. The Music mini player and full screen player are not customizable.
