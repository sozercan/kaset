# ADR-0058: Deep Color Match

## Status

Accepted

## Context

Deep Color Match is an opt-in setting (Settings → General → Appearance → Color Match) that colors the background, text, controls, and glass in both YouTube Music and YouTube. Browsing pages follow the current track or video. Albums, playlists, artists, podcasts, and channels follow their own artwork. The Music full-screen and mini players always follow the track.

Kaset already had per-page accent gradients and a brand accent color. Stacking another layer on them would mix two palettes, and recoloring only the background leaves text and controls looking detached from it.

## Decision

**One theme per window.** `DeepColorScope` resolves a `DeepColorTheme` and puts it in the environment. A missing theme means the feature is off, and every themed style then falls back to the stock value. While the feature is on, `accentBackground` draws nothing and only registers the page's artwork.

**Separate playback sources.** Music and YouTube each have a `DeepColorService` so a video or channel cannot recolor the Music mini player. YouTube uses the current video thumbnail, with a standard thumbnail for direct links. Channel and playlist pages try the avatar or cover first, then the first video's thumbnail. The watch page, sidebar, and docked player share the thumbnail theme. Popping out stops Live sampling. The open watch page keeps its own thumbnail colors even if the floating player advances. Browsing follows the current video once the page closes. Only the mesh changes color during Live playback, keeping control and text colors stable.

**One background per window.** `DeepColorService` keeps a stack of open pages. The newest page with a palette wins, and a page that is still loading keeps the colors already on screen, so navigation fades between colors instead of flashing. The background sits behind `NavigationSplitView`, so the sidebar and player glass pick it up.

**Fast color changes.** Text and controls change over 0.35 s and the background over 0.7 s, both easing out so the change is visible at once. `DeepColorService` keeps up to 256 palettes for previously displayed artwork. Color Match requests playback artwork only for the current item. Music waits until startup decides whether the restored session belongs to the current guest or signed-in context. Skipping to uncached artwork can delay the color change, but a migrated YouTube backdrop preference cannot trigger requests for unplayed Music queue entries. The cache avoids repeating the clustering work, which is more expensive than the 8×8 average in [ADR-0044](0044-image-cache-and-palette-work.md).

**Optional parts.** Every switch is off by default, so the app looks the same until someone turns them on. With Home Background off, Home and other pages without their own artwork get a neutral background, while accents and controls still follow the track or video. Home Background and Background Style remain editable when Color Match is off.

**Shared background styles.** Static draws the artwork mesh only during color changes and resizing. Animated adds continuous motion. Live follows the current YouTube watch position using the corresponding storyboard cell, falling back to numbered stills and then the thumbnail. The mesh takes hues from the sample while staying within the thumbnail theme's contrast range. Music, live streams, Shorts, ads, and other pages keep static artwork in Live mode. Reduce Motion, Reduce Transparency, and Low Power Mode select Static without changing the saved style.

**Live image requests.** The watch page prepares up to eight storyboard sheets per video, independent of playback position. Missing or incomplete coverage triggers a batch of three numbered stills. This can fetch more images up front, but the image provider cannot infer a seek from which image the background requests. Playback samples use only the memory cache. An evicted image falls back to available artwork.

**Migration.** Background Style replaces Background Animation and YouTube’s separate Ambient Backdrop. A saved Color Match choice takes precedence. Otherwise an explicitly enabled backdrop or a selected backdrop style enables Color Match unless the backdrop was disabled. An active Live selection takes priority, followed by Glow or enabled Background Animation, which select Animated. Soft and fresh installs use Static. The first load saves the selected style so legacy keys cannot override later changes.

**Surfaces come from the background.** Chips, hovered rows, and selections use `surface`, the leading background color shifted in lightness. Gray or accent overlays looked foreign on a colored page. On bright artwork the surface goes darker instead of lighter, so text on it keeps its contrast.

**Palettes in OKLab.** `ArtworkPalette` clusters a 40×40 sample and ranks clusters by area and chroma. Neutral artwork stays neutral. `DeepColorTheme` assigns roles by lightness and chroma:

| Role | Dark lightness | Notes |
|---|---|---|
| Ambient background | 0.21–0.31 | Low chroma, several hues side by side |
| Immersive background | up to 0.47 | Follows the artwork's own lightness |
| Primary text | contrast of at least 6:1 | Near white when ambient, tinted when immersive |
| Secondary and tertiary text, accent | contrast of at least 4.5:1 | Measured against the lightest or darkest point the moving background reaches, with and without a row highlight |

Targets include 3% headroom for the shader’s one-level dither and rounding to 8-bit sRGB. If a tinted color cannot reach its target, white or black is used instead.

Nearby hues are pulled toward the leading one. Without that, darkened yellow turns green next to red, and grays look tinted with the complementary color.

**Metal instead of SwiftUI animation.** The mesh moves for as long as the window is visible, so [ADR-0040](0040-core-animation-for-repeating-animations.md) rules out `MeshGradient` in a `TimelineView`. Core Animation cannot warp a gradient, so `DeepColorMeshView` draws one fragment shader into a quarter-resolution `CAMetalLayer`. It runs at 12 fps on browsing pages, 15 fps on detail pages, 24 fps in the player, and 60 fps during color changes. Offscreen renders showed no visible cost: quarter and half resolution differ by 0.33 of 255 on average, which is dithering noise, and at these rates a color moves at most 2 levels per frame. Continuous motion runs only in Animated mode and stops when the window is occluded or covered by the full-screen player. The shader is compiled from source at launch because SwiftPM command-line builds do not compile `.metal` files.

**Explicit text styles.** `Text.foregroundStyle(.secondary)` derives its color from the primary style and ignores the second argument of `foregroundStyle(_:_:_:)`, unlike the same modifier on other views. Views in both sources therefore use `.artworkSecondary` and `.artworkTertiary`, which resolve to the system styles when there is no theme.

**Tinted captions.** Secondary text on browsing pages takes a strong tint from the artwork, at most 0.15 chroma, and titles a lighter one, at most 0.07. When the supporting color is nearly gray, it uses the accent hue instead, so captions stay gray only for monochrome artwork.

**Captured caption color.** Home cards draw their captions into cached images and redraw them when the color differs from the previous card's. `EnvironmentValues` stored from `@Environment(\.self)` does not keep the old theme, so reading the previous card's theme later returns the new one. `HomeItemCard` therefore resolves the caption color once, when it is created.

## Consequences

- With the feature on and the window visible, a debug build uses about 2–3% CPU.
- New views in either source should use the `artwork…` styles and `ArtworkDivider`, and detail pages should register artwork with `accentBackground` or `deepColorPage`.
- Glass gets a theme-colored fill under its content, because macOS drops glass tint in inactive windows and text would lose contrast over bright artwork.
- Settings and sheets keep their stock appearance.
