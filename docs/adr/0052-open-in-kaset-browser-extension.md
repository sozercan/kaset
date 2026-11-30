# ADR-0052: Open in Kaset browser extension

## Status

Accepted

## Context

Kaset plays YouTube and YouTube Music links delivered with `open -a Kaset URL`, but a browser has no
simple way to send the video it shows. Generic launcher extensions need a native helper installed
outside the browser's store and hand-written settings, which non-technical users give up on
([#596](https://github.com/sozercan/kaset/issues/596)).

Browsers can open a custom-scheme link without a helper. Kaset registers `kaset://`, but its routes
take a video ID and always play through YouTube Music, so a regular YouTube video would play in the
wrong mode, and the extension would have to reimplement Kaset's URL parsing.

Safari web extensions must ship inside a macOS app as an app extension. Safari loads one from an app
outside the App Store only when the app is signed with a Developer ID and notarized (Safari 18.4 and
later), or when the user allows unsigned extensions, which Safari resets each time it quits.

## Decision

- Add `kaset://open?url=URL`. Kaset parses the wrapped `http` or `https` link with the same
  `URLHandler` rules it uses for links delivered directly, so YouTube videos open in YouTube mode and
  YouTube Music videos play as songs. Other schemes, including nested `kaset://` links, are rejected.
- Ship one Manifest V3 extension in `BrowserExtension/` for both browsers. It offers a toolbar
  button and two context menu items, and it acts only on watch pages and `youtu.be` links, the
  targets Kaset starts playback for. It requests only `activeTab`, `contextMenus`, and `scripting`,
  so it shows no host-access warning, and it uses `scripting` only to pause the page's media when
  sending the current page.
- Chrome loads `BrowserExtension/` unpacked or from a store package and opens the `kaset://open`
  link by updating the current tab, which shows Chrome's external-protocol prompt.
- Safari's copy is embedded by `Scripts/build-app.sh` as `KasetSafariExtension.appex`. The packaging
  step adds `nativeMessaging` to the copied manifest, and the extension sends the link to the
  `KasetSafariExtension` native handler. The handler accepts only `kaset://open` links and opens
  them with its containing app, so debug and release builds don't receive each other's links.
- The extension chooses native messaging by checking its own manifest, so one script serves both
  browsers and the Chrome package never asks for `nativeMessaging`.
- The handler is a SwiftPM executable linked with `_NSExtensionMain` as its entry point, because
  SwiftPM has no app extension product. It runs in its own sandbox with no extra entitlements and
  is signed before the app.

## Consequences

- Safari users get the extension with Kaset and no second download, but until releases are signed
  with a Developer ID and notarized, Safari hides it unless the user allows unsigned extensions.
- Each GitHub release attaches the Chrome extension as a zip, versioned like the app. Until it is
  published to the Chrome Web Store, a manual step outside the release workflow, Chrome users load
  it unpacked with Developer mode on.
- `Scripts/verify-release-app.sh` fails when the Safari extension is missing, has the wrong bundle
  identifier or extension point, or lacks `nativeMessaging`.
- Playlists, channels, and Shorts aren't offered, because `URLHandler` doesn't start playback for
  them. Supporting them later means extending `URLHandler` and the extension's URL patterns together.
- Chrome sends links to whichever Kaset copy Launch Services picks for `kaset://`.
