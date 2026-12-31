# ADR-0051: Trackpad swipe to go back

## Status

Accepted

## Context

Pushed pages in Kaset go back only with the toolbar button. Browsers and Finder also go back with
the trackpad's "Swipe between pages" gesture, which users expect in a native macOS app.

SwiftUI has no swipe-back for `NavigationStack` on macOS, and its view tree limits where a recognizer
can live:

- SwiftUI detaches a covered page's views from the window, including a background on the stack, so
  only the page on top can receive events. The stack itself can't carry the recognizer.
- Inside a `NavigationSplitView`, pushed pages take the split view's environment, not the stack's, so
  a pushed page can't read its stack's state from the environment.
- System Settings → Trackpad delivers the gesture in two shapes: two-finger swipes arrive as phased,
  precise scroll events, and three-finger swipes arrive as one discrete `.swipe` event. The
  "two or three fingers" setting delivers both.
- Horizontal shelves and carousels scroll with the same two-finger motion.

## Decision

### Wiring

- `.navigationSwipeBack(path:)` on each `NavigationStack` with a path puts a
  `NavigationSwipeBackAction` (can go back, go back) in its root content's environment.
- The destination builders read that action where they are declared and apply
  `.navigationSwipeBackTarget(_:)` to every pushed page. The target registers an AppKit view with the
  monitor, draws the indicator, and puts the action back into the pushed page's environment, so
  destinations the page declares itself get it too.
- Views that declare their own destinations use `.swipeBackNavigationDestination(for:destination:)`,
  which does the same. A page pushed with `navigationDestination(isPresented:)`, such as All
  Episodes, isn't on the path, so its target's action clears the flag instead.
- The indicator is a chevron that enters from the left edge in every layout direction, because the
  gesture is a rightward swipe in right-to-left languages too.
- Settings → General → Swipe to Go Back turns the gesture off.
- While an overlay covers the window's pages, such as the command bar, the window sets
  `navigationSwipeBackSuspended` and pushed pages remove their targets. A target matches by window
  location, so a page under a clear full-window overlay would otherwise still take the swipe.

### Recognition

- One app-wide local event monitor, `NavigationSwipeMonitor`, routes each gesture to the innermost
  registered page under the pointer that can go back. It finds pages by window location; covered
  pages are detached, so only the page on top matches.
- The monitor stays installed after the last page unregisters. Going back to a root page
  unregisters the page that tracked the swipe, and the swipe's momentum, which arrives after that,
  must still be swallowed. With no pages registered it returns each event untouched.
- Two-finger swipes are tracked by the pure `NavigationSwipeTracker`, fed with deltas normalized so a
  positive `dx` means the fingers moved right. Fingers moving right read as a positive delta with
  natural scrolling and a negative one without.
  - The direction is decided after 8 points of travel, so a vertical scroll that starts with a
    little sideways motion stays a scroll. Only mostly rightward motion (`dx > 2 × |dy|`) is taken.
  - Once tracking, the offset clamps at zero rather than going negative, as AppKit's
    `NSEventSwipeTrackingLockDirection` clamps its gesture amount. Releasing past 140 points goes
    back; anything shorter cancels.
  - Whether the gesture may go back is decided once, when it begins, and holds for the whole
    gesture.
- A tracked swipe consumes its events and then its momentum. If the content received the gesture's
  first events while the direction was undecided and the swipe is then cancelled, the terminal
  event passes through so a scroller can settle instead of being left without the end of a gesture
  it began.
- A three-finger swipe goes back on a negative `deltaX`, which AppKit reports for fingers moving
  right. One that arrives while a tracked swipe runs, or within a second after it went back, is
  treated as the same gesture and ignored.

### Horizontal scrollers

- A gesture that begins over a horizontal scroller with room to scroll the way the swipe moves it
  belongs to the scroller for its whole duration, as a browser page keeps the swipe until it
  reaches that edge. A gesture that begins at that edge can go back.
- Rightward fingers move content toward its leading edge with natural scrolling and toward its
  trailing edge without, so the direction comes from that setting rather than the event's delta,
  which can be zero on the event that settles the direction.
- The monitor searches the view tree under the pointer rather than following `hitTest(_:)`, because
  SwiftUI's hit testing lands in the page's vertical scroll view and skips the nested horizontal
  ones. The search runs only when a gesture begins, so ordinary scrolling doesn't pay for it.
- SwiftUI scrolls a full-width shelf under the sidebar by insetting its clip view, so the scroll
  range starts at the inset leading edge rather than at the document's. A vertical page's insets are
  on the scroll view, not the clip view, so its horizontal range stays empty.

## Consequences

- Every new destination builder, and every view that declares its own destinations, must attach the
  swipe-back target, or its pages don't respond to the gesture.
- The monitor sees every scroll and swipe event in the app. It must return events it doesn't track
  untouched, and its per-event work outside a gesture's start stays minimal.
- There is no forward gesture: popping a page discards it from the `NavigationPath`, so there is no
  forward history to return to.
- The gesture logic in `NavigationSwipeTracker` and the scroll-room rule are unit tested. Event
  delivery from the trackpad and SwiftUI view attachment are verified only in a running app.

## Extension: mouse back and forward navigation

View → Back and Forward use the same history through SwiftUI focused scene values. Only the active stack publishes commands, so an auxiliary window cannot navigate a background stack. The Back shortcut and translations build on [#578](https://github.com/sozercan/kaset/pull/578).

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

### Mouse event monitoring

The same local event monitor handles unmodified buttons 3 and 4 and consumes the paired mouse-up only after handling a mouse-down. The most recently registered visible pushed page in the event window takes precedence over its stack root. The root target supports Forward when there are no pushed pages. Only trackpad recognition is gated by the swipe preference. Sheets, the Command Bar and the fullscreen music player suspend navigation.
