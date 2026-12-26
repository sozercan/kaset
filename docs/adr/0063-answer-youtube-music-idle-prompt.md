# ADR-0063: Answer YouTube Music's idle prompt

## Status

Accepted

## Context

YouTube Music asks idle listeners whether they are still there. When a track starts, the page
compares the time since the last keyboard or mouse activity with a threshold from the `next`
response. Past it, the page opens a "Video paused. Continue watching?" dialog
(`ytmusic-you-there-renderer`) and pauses the video about a second into the track.

Kaset drives the page from Swift and never sends it keyboard or mouse input, so after a long
listening session every track start crosses the threshold. The dialog opens inside the hidden 1×1
player WebView, where the user can't see or answer it. Playback stops shortly after a track starts
and stays paused until the user presses play, and the dialog stays open in the page afterwards.
Relaunching resets the page's activity clock, which made the bug look intermittent.

[ADR-0058](0058-experimental-native-audio.md) moved most music to AVFoundation, which never shows the
prompt. Tracks that fall back to the web player, and song videos, still play in the page and can still
hit it.

## Decision

- Inject `PlaybackIdlePromptScript` at document start in the singleton player WebView.
- While media plays, the script updates the page's last-activity time (`window._lact`), forcing an
  update on media start events and at most every 30 seconds during playback. Playback a user
  started in Kaset counts as activity, the way a click in the page would.
- The script only updates `_lact` once the page has set it. The page installs its own activity
  listeners only when `_lact` is still unset, so creating it early would disable them.
- As a fallback, when a media element pauses the script watches for a rendered idle prompt for
  three seconds and clicks its confirm button. Confirming closes the dialog, and the page resumes
  playback itself. Prompts that aren't rendered, such as stale copies left in the DOM, are ignored.

## Consequences

- Long sessions no longer pause a second into a track, and no invisible dialog is left open in the
  player page.
- Kaset depends on YouTube Music's `_lact` global and on the prompt's element names. If they change,
  the script does nothing and the old pause returns; it doesn't break playback.
- A user who leaves Kaset playing unattended is never asked whether they are still listening, as
  with a native music app.
