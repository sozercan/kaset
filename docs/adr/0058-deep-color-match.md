# ADR-0058: Deep Color Match

## Status

Accepted

## Context

Deep Color Match is an opt-in setting (Settings → General → Appearance → Color Match) that colors the background, text, controls, and glass in both YouTube Music and YouTube. Browsing pages follow the current track or video. Albums, playlists, artists, podcasts, and channels follow their own artwork. The Music full-screen and mini players always follow the track.

Kaset already had per-page accent gradients and a brand accent color. Stacking another layer on them would mix two palettes, and recoloring only the background leaves text and controls looking detached from it.

## Decision

**One theme per window.** `DeepColorScope` resolves a `DeepColorTheme` and puts it in the environment. A missing theme means the feature is off, and every themed style then falls back to the stock value. While the feature is on, `accentBackground` draws nothing and only registers the page's artwork.

**Separate playback sources.** Music and YouTube each have a `DeepColorService` so a video or channel cannot recolor the Music mini player. YouTube uses the current video thumbnail, with a standard thumbnail for direct links. Channel and playlist pages try the avatar or cover first, then the first video's thumbnail. On watch pages with an ambient backdrop, the video keeps its own background and standard text colors while the sidebar and docked player follow the thumbnail.

**One background per window.** `DeepColorService` keeps a stack of open pages. The newest page with a palette wins, and a page that is still loading keeps the colors already on screen, so navigation fades between colors instead of flashing. The background sits behind `NavigationSplitView`, so the sidebar and player glass pick it up.

**Fast color changes.** Text and controls change over 0.35 s and the background over 0.7 s, both easing out so the change is visible at once. `DeepColorService` keeps up to 256 palettes and prepares the next queued track, so returning to a page or skipping needs no extraction. [ADR-0044](0044-image-cache-and-palette-work.md) advises against caching palettes, but that covers an 8×8 average; clustering takes 2–5 ms in an optimized build and about 50 ms in a debug build.

**Optional parts.** Every switch is off by default, so the app looks the same until someone turns them on. With Home Background off, Home and other pages without their own artwork get a neutral background, while accents and controls still follow the track or video. With Background Animation off, the mesh stands still and draws only during color changes and resizing.

**Surfaces come from the background.** Chips, hovered rows, and selections use `surface`, the leading background color shifted in lightness. Gray or accent overlays looked foreign on a colored page. On bright artwork the surface goes darker instead of lighter, so text on it keeps its contrast.

**Palettes in OKLab.** `ArtworkPalette` clusters a 40×40 sample and ranks clusters by area and chroma. Neutral artwork stays neutral. `DeepColorTheme` assigns roles by lightness and chroma:

| Role | Dark lightness | Notes |
|---|---|---|
| Ambient background | 0.21–0.31 | Low chroma, several hues side by side |
| Immersive background | up to 0.47 | Follows the artwork's own lightness |
| Primary text | contrast of at least 6:1 | Near white when ambient, tinted when immersive |
| Secondary and tertiary text, accent | contrast of at least 4.5:1 | Measured against the lightest or darkest point the moving background reaches, with and without a row highlight |

Targets include 2% headroom for dithering. If a tinted color cannot reach its target, white or black is used instead.

Nearby hues are pulled toward the leading one. Without that, darkened yellow turns green next to red, and grays look tinted with the complementary color.

**Metal instead of SwiftUI animation.** The mesh moves for as long as the window is visible, so [ADR-0040](0040-core-animation-for-repeating-animations.md) rules out `MeshGradient` in a `TimelineView`. Core Animation cannot warp a gradient, so `DeepColorMeshView` draws one fragment shader into a quarter-resolution `CAMetalLayer`. It runs at 12 fps on browsing pages, 15 fps on detail pages, 24 fps in the player, and 60 fps during color changes. Offscreen renders showed no visible cost: quarter and half resolution differ by 0.33 of 255 on average, which is dithering noise, and at these rates a color moves at most 2 levels per frame. It stops when the window is occluded, when Reduce Motion or Low Power Mode is on, when Background Animation is off, and behind the full-screen player. The shader is compiled from source at launch because SwiftPM command-line builds do not compile `.metal` files.

**Explicit text styles.** `Text.foregroundStyle(.secondary)` derives its color from the primary style and ignores the second argument of `foregroundStyle(_:_:_:)`, unlike the same modifier on other views. Views in both sources therefore use `.artworkSecondary` and `.artworkTertiary`, which resolve to the system styles when there is no theme.

## Consequences

- With the feature on and the window visible, a debug build uses about 2–3% CPU.
- New views in either source should use the `artwork…` styles and `ArtworkDivider`, and detail pages should register artwork with `accentBackground` or `deepColorPage`.
- Glass gets a theme-colored fill under its content, because macOS drops glass tint in inactive windows and text would lose contrast over bright artwork.
- Settings and sheets keep their stock appearance.
