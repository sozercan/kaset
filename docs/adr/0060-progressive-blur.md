# ADR-0060: Progressive blur with a private filter

## Status

Accepted

## Context

Content scrolling under the page title and the player bar was faded with gradients. We want it to blur gradually instead. Public API has no blur whose radius varies across a view: materials blur evenly, and masking one only changes its opacity, so sharp content shows through the faded part.

## Decision

`ProgressiveBlur` hosts a `CABackdropLayer` with the `variableBlur` `CAFilter`. Both are private QuartzCore classes. They are looked up by name, and the filter's input keys are checked before any are set.

- **Two layers.** A light blur grows to 6 pt toward the window edge. Above it, a shorter gradient goes from the theme's background color at that edge to clear. The gradient must sit above the blur: fading the content underneath let the blur smear bright artwork back over the edge. Larger radii (14 and 18 pt) turned artwork into smudges.
- **Accent pages.** Without Color Match, playlist, artist, and podcast pages keep their accent background. A plain gradient would cover it, so content fades out instead.
- **Soft falloff.** Both use a quintic curve, and the blur is eased further so its inner end has no visible start.
- **Ramp with scrolling.** At the top, both grow over the first 40 pt of scrolling, so a page at rest is sharp. `topFade` must therefore be attached to the page's scroll view.
- **Size.** At the top, the blur covers the toolbar plus 32 pt and the gradient the toolbar plus 18 pt. At the bottom, where the system effect below is unavailable, they are 88 pt and 112 pt high; the player occupies 60 pt. Pages end about 24 pt above the player, so a taller gradient would dim the last row even at the end of the page. The gradient reaches further than the blur so rows above the player dim before they soften. With the blur reaching further, the last visible row looked smeared.
- **System effect under the player.** On macOS 26 and later the player bar uses `safeAreaBar` and the soft scroll edge effect instead of the private blur. Rows stay sharp up to the bar, as in Apple's apps, and content behind and below it fades. `scrollEdgeEffectHidden` does not turn that effect off for a `safeAreaBar`, so `playerBarSafeArea` attaches both a `safeAreaInset` and a `safeAreaBar` and puts the player in one of them. The page keeps its identity when the setting changes. macOS 15 and the macOS 15 appearance setting keep the private blur. The top edge keeps it on every version.
- **Setting.** Progressive Blur is off by default, works without Color Match, and applies to both YouTube Music and YouTube. Both docked player bars share the same bottom edge. Inline video controls and detached video windows keep their original fade. The watch page uses the same top color gradient in every background style.
- **Fallback.** Support is checked at run time instead of by macOS version, so it stays correct if an update removes the filter. Without the filter, or with Reduce Transparency on, the switch is off and disabled with the reason, and the previous fades stay. Launch a debug build with `KASET_DEBUG_DISABLE_EDGE_BLUR=1` to test this.

## Consequences

- An app using these classes would be rejected from the Mac App Store. Kaset is distributed directly, so this does not affect it.
- A macOS update can change or remove the filter. Check the blur on each new macOS release.
