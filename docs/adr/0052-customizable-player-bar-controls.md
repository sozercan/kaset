# ADR-0052: Customizable player bar controls

## Status

Accepted

## Context

The YouTube Music player bar shows every control at once: like and dislike, the mix tracklist,
AirPlay, shuffle, previous/play/next, repeat, volume, lyrics, queue, video, and mini player. Some
users only want transport and volume, and asked for a way to hide the rest
([#646](https://github.com/sozercan/kaset/issues/646)).

## Decision

- Right-clicking the player bar's controls opens a **Show in Player Bar** menu with a checkmark
  toggle for each hideable control and a **Show All Controls** reset. The song details area keeps its
  existing song context menu.
- `PlayerBarControl` lists the hideable controls. Previous, play/pause, and next are always shown, so
  the bar never loses playback.
- `SettingsManager.hiddenPlayerBarControls` stores the hidden set as raw values under
  `settings.hiddenPlayerBarControls`. Storing what is hidden, not what is shown, means a control added
  later appears by default, and unknown stored values are dropped on load.
- The trailing options section shrinks to fit its visible buttons, so the timeline takes the freed
  width. The song details section keeps its fixed width, as it already does for accounts without
  like and dislike.
- Hiding the video button keeps its `⇧⌘V` shortcut working through a hidden button, because the
  shortcut has no menu command.

## Consequences

- A new player bar control must decide whether it is hideable and, if so, get a `PlayerBarControl`
  case.
- The customization applies only to the YouTube Music player bar, not to the mini player, the full
  screen player, or the YouTube video player bar.
