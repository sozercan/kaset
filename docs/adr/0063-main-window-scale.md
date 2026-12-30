# ADR-0063: Main window scale

## Status

Proposed

## Context

Both sources mix fixed-size artwork, explicit fonts, system text styles and AppKit views. A font preference alone leaves fixed rows and controls unchanged. A drawing transform alone lets a grid lay out columns outside the visible window.

## Decision

Store a single percentage in `SettingsManager` for both sources. Default to 100% and use the same discrete steps in Settings and the View menu. Keep ⌘0 assigned to the main window.

Pass the preference through the SwiftUI environment inside the main window. Scale system fonts at their point of use, before layout and rasterization. On macOS 26 and later, text styles use SwiftUI's font scaling. Earlier systems use the matching preferred AppKit font. The AppKit music shelf measures and draws each card at its target size.

Use the same percentage for sidebar limits, adaptive grids, thumbnail requests and player controls. Keep the WebKit video surface at its actual size in the window. A view-wide transform can soften text and images and distort the relationship between native layout and the video viewport. Avoid changing the identity of the navigation stacks, player or overlays when the preference changes.

## Consequences

- Both sources share the preference. The system title bar, menus, Settings and detached windows keep their native dimensions.
- The window keeps its existing size limits. Related videos move below the main column at narrow widths. When the visible Music or YouTube controls would overflow, use the largest step that fits the player bar.
- New main-window labels with explicit type sizes should use `windowFont`. Size fixed controls and artwork with `mainWindowScale` from the environment. Let flexible containers reflow naturally.
