# ADR-0061: Sidebar Style and Collapsible Sections

## Status

Accepted

## Context

The sidebar used the stock list row spacing, with an extra inset on top of the system margin, and sections could not be collapsed. The design follows the dotMD sidebar: compact rows, a Liquid Glass selection, a light hover fill, and section headers that collapse.

dotMD builds its sidebar from a `ScrollView`. Kaset cannot do the same without losing the outline semantics that VoiceOver and the UI tests use, and the native reordering of pinned playlists.

## Decision

**Keep `List(.sidebar)` and restyle its rows.** [ADR-0021](0021-liquid-glass-sidebar-slide-under.md) still applies. `sidebarListRow()` cancels part of the list margin, so every row sits 6 pt from the column edge. `sidebarChrome()` draws the hover fill and the selection. Music and YouTube share both.

**Selection.** The selected row is a glass rectangle with 8 pt corners. Color Match fills it with the theme's `surface` color at `surfaceOpacity`, which the contrast checks in [ADR-0059](0059-deep-color-match.md) already cover. Without a theme it is white in light mode and plain glass in dark mode. macOS 15 has no Liquid Glass, so the selection there is the same fill with a hairline border and no material: a material on top of the sidebar's own material is barely visible. Increase Contrast adds an outline.

**Section headers are rows.** A `List` section header merges its controls into one accessibility element, which hides the Create Playlist button from VoiceOver. `List` sections also add spacing that cannot be changed on macOS. The sidebar is therefore one flat list with header rows and 12 pt between groups. A header has the header trait and reports Expanded or Collapsed. Collapsed sections are saved per source.

**Profile.** The profile sits in the footer, above the source switcher, so it stays visible while the list scrolls, and its account menu opens upward. It was briefly the first row of the list, above Search; that was reverted to keep the account switcher where people expect it. It has no surface or hover fill, and its avatar is as tall as the name and handle together and starts at the same edge as the row icons. The loading, error, and guest states share its layout, guest and error captions wrap to two lines, and the error state is a button, so the keyboard can reach it.

**Source switcher.** The Music/YouTube switcher stays at the bottom, on a plain fill with a hairline border, so glass is never drawn on glass. The fill is darker than the sidebar, except in light mode when the Color Match `surface` color is darker than its `base`: there the fill is lighter, so the selection still stands out. Increase Contrast makes the border solid. `MainWindow` places one footer, with the profile and the switcher, below both sidebars. With one switcher per sidebar, changing the source cross-faded two copies, and a label slid in with the selection. Only the glass selection moves now. The unselected segment and the profile subtitle use the theme's `tertiary` color, or the system secondary style without a theme.

**Footer fade.** The list fades out above the footer through a mask, applied before the sidebar material so the material still reaches behind the footer. Extra bottom space keeps the last row clear of the fade. The system bottom edge effect drew a hard line on the first launch, and it does not exist on macOS 15.

**System preferences.** Row height, icon, and text follow the sidebar icon size in System Settings. Reduce Motion removes the press scale and the hover, collapse, and switcher animations. Right-to-left languages mirror the layout, including the chevron of a collapsed section.

## Consequences

- New sidebar items should use `KasetSidebarRow`, and new sections should use `CollapsibleSidebarSection` with a `SidebarSection` case.
- Create Playlist is always visible instead of appearing on hover.
- An item in a collapsed section can be selected while its row is hidden.
