# ADR-0063: Mouse back and forward button navigation

## Status

Accepted

## Context

Kaset supports going back via the toolbar button and trackpad swipe gestures (ADR-0051), but typical
multi-button mice send standard back (button 3) and forward (button 4) `otherMouseDown`/`otherMouseUp`
events that Kaset did not handle. In addition, popping a page from a SwiftUI `NavigationPath`
discarded it, so there was no forward history to return to.

Mouse navigation also differs from trackpad swipe gestures in several ways:

- Users expect mouse back and forward buttons to work anywhere in the active window (including over
  the sidebar, toolbar, or player bar), not only while the pointer is strictly inside a pushed detail
  page.
- Returning to a section root (`NavigationPath.isEmpty`) must still allow going forward to the page
  that was just popped, even though no pushed destination view is mounted on top of the stack.
- Disabling Settings → General → Swipe to Go Back disables trackpad swipe gestures, but should not
  disable hardware mouse back and forward buttons.
- Consuming `otherMouseDown` without consuming its paired `otherMouseUp` can leak stray events into
  embedded `WKWebView` surfaces (such as the inline YouTube watch player).
- Presenting a modal sheet, the Command Bar, or the full-screen music player must prevent mouse
  buttons from navigating hidden stacks behind them.

## Decision

### Forward history per navigation stack

- `NavigationForwardHistory` (`Views/SharedViews/NavigationHistory.swift`) maintains a bounded
  (50-entry) stack of `NavigationPath` snapshots per `NavigationStack`, owned by
  `NavigationPathHistoryController` inside `.navigationSwipeBack(path:resetID:)`.
- `NavigationPath` is a value type conforming to `Equatable`, so snapshotting a path before a
  single-level pop preserves the exact route stack without requiring a custom router or changing any
  destination model types.
- Programmatic pops (`goBack`) record the previous path synchronously and store the resulting
  `pendingPath` so SwiftUI's coalesced `.onChange` update neither double-records nor discards rapid
  multi-click sequences.
- External single-level pops (such as clicking SwiftUI's toolbar Back button) are detected by
  `oldCount - newCount == 1` and push `oldPath` onto the forward stack, so Mouse Forward works after
  going back via toolbar button, trackpad swipe, or mouse button.
- Pushing a new destination, replacing the path, or popping multiple levels at once clears the
  forward stack (standard browser branching semantics). Switching between pinned sidebar items passes
  `resetID: item.contentId` so forward history never leaks across pinned items.
- All Episodes uses a value in the same path as its podcast show. Both levels can be restored.
- Account changes reset history, and playlist deletion discards the removed route instead of recording a reversible pop.

### Mouse event monitoring and target routing

- `NavigationSwipeMonitor` extends its single app-wide local event monitor to
  `[.scrollWheel, .swipe, .otherMouseDown, .otherMouseUp]`.
- `NavigationMouseButton` maps unmodified button 3 to `.back` and button 4 to `.forward`. Holding
  Command, Option, Control, or Shift ignores the click, while Caps Lock, Num Lock, and Function flags
  do not interfere.
- `.navigationSwipeBack(path:resetID:)` attaches one mouse target at the root of each stack.
  Mouse events use the most recently registered visible root in the event window unless it has
  a sheet. Trackpad events still use the pushed page under the pointer.
- When a mouse button triggers navigation, any in-progress trackpad swipe indicator is cancelled and
  both the `otherMouseDown` and its paired `otherMouseUp` are consumed.
- `MainWindow` suspends navigation targets while either the Command Bar or the full-screen music
  player overlay is visible.

## Consequences

- Mouse back (button 3) and forward (button 4) navigation works consistently across all YouTube Music
  and YouTube navigation stacks, including pinned sidebar items, Liked Music, and Podcast All
  Episodes.
- Going back via toolbar button, trackpad swipe, or mouse back populates forward history for mouse
  forward.
- Navigation remains scoped to each section's `NavigationStack` (consistent with the toolbar back
  button and ADR-0051); switching sidebar sections resets or isolates history per section.
- Swift Testing covers history and button mapping. Physical mouse event delivery requires a manual check.
