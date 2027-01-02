# ADR-0064: Playback and discovery controls

## Status

Accepted

## Context

Playlist management actions compete for space with playback and search. A volume change can affect a shared speaker, while a queue that is waiting for more tracks looks like one that has finished. Hiding Shorts previously affected only the sidebar and search.

## Decision

- Keep Play, Shuffle and search in the playlist header. Secondary actions stay inline when they fit. When space runs out, management actions move into More first, then queue actions. More is hidden when everything fits. Shuffle applies to this collection without changing global shuffle preferences.
- Let the current volume target determine the popover. Use a named, horizontal receiver control only when Kaset controls native AirPlay volume. Local volume keeps the compact vertical slider. Fullscreen controls respect the top safe area and reserve traffic-light space only in windowed mode.
- Keep playback intent and failed-page recovery in the queue loader, independent of whether the queue is visible. Only a pending automatic advance shows delayed progress. A retry reads more songs without starting a new queue or overriding a pause.
- Show Shorts is a presentation preference for discovery surfaces. Keep the existing inverted preference key so upgrades preserve the user's choice. Hide the auto-advance setting without erasing it. Supported watch links, history and saved playlists stay accessible.

## Consequences

Changing a presentation preference can update loaded results without refetching. When filtering leaves no new visible videos, paging must offer manual continuation instead of repeatedly requesting hidden items. Unnamed or unsupported output routes never display a guessed receiver name.
