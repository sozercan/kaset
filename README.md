<h1 align="center">Kaset Pro</h1>

<p align="center">A native macOS client for YouTube Music and YouTube with offline music downloads, built with Swift and SwiftUI.</p>

<table>
  <tr>
    <th>YouTube Music</th>
    <th>YouTube</th>
  </tr>
  <tr>
    <td><img src="docs/screenshot-ytm.png" alt="Kaset Pro YouTube Music screenshot"></td>
    <td><img src="docs/screenshot-yt.png" alt="Kaset Pro YouTube screenshot"></td>
  </tr>
</table>

## What Kaset Pro adds

Kaset Pro builds on [Kaset](https://github.com/sozercan/kaset) by adding local M4A downloads and offline playback.

- **Offline downloads.** Download individual songs, full albums, or playlists from track menus, playlist headers, or the player bar.
- **Local M4A playback.** Play downloaded tracks with `AVAudioPlayer` without an internet connection or an active sign-in.
- **Downloads view.** Browse, search, shuffle, play, and delete downloaded tracks in the Downloads sidebar section.
- **Seamless integration.** Equalizer, Control Center Now Playing, media keys, queue management, and lyrics work identically for local and streamed tracks.
- **Storage management.** Track disk usage and clear all downloads in Settings under Music.

## Features from Kaset

### Music and video

- **Native macOS interface.** Apple Music style layout with Liquid Glass player bars, sidebar navigation, and a Music or YouTube source toggle.
- **YouTube Music playback.** Plays DRM-protected YouTube Music streams using your signed-in session.
- **[YouTube support](docs/youtube.md).** Browse recommendations, search, subscriptions, Shorts, Watch Later, history, comments, and video playback with captions, quality selection, and picture in picture.

### Playback

- **Equalizer.** System-wide 6-band parametric EQ with presets applied to Kaset's audio output.
- **Lyrics.** Plain and synced line-by-line lyrics, with on-device explanations and mood analysis on macOS 26 or later.
- **Queue management.** View, reorder, shuffle, and clear the playback queue.
- **Smart Shuffle.** Blends recommended tracks into the queue at a configurable interval.
- **Background audio.** Playback continues when you close the window and stops when you quit.
- **Track notifications.** System notifications with track artwork when a new song starts.

### Library and discovery

- **Library access.** Browse playlists, liked songs, and subscribed podcasts, and create or edit your own playlists.
- **Explore.** Browse new releases, charts, and moods and genres.
- **Podcasts.** Listen to podcasts with episode progress tracking.
- **Search and history.** Find songs, albums, artists, playlists, and podcasts, and revisit recently played tracks.

### macOS integration and automation

- **System controls.** Now Playing in Control Center, media keys, Dock menu controls, Force Touch haptics, and the native share sheet.
- **Apple Intelligence.** On-device natural language commands, lyrics explanations, and playlist refinement on macOS 26 or later.
- **[Keyboard shortcuts](docs/keyboard-shortcuts.md).** Keyboard control for playback and navigation.
- **Localization.** Available in 18 languages under Settings, General, Language.
- **[Extensions](docs/extensions.md) and [Open in Kaset](docs/browser-extension.md).** Load WebKit extensions such as uBlock Origin Lite and SponsorBlock, or send links from Chrome and Safari.
- **[URL scheme](docs/url-scheme.md), [Shortcuts](docs/shortcuts.md), and [AppleScript](docs/applescript.md).** Open tracks with `kaset://play?v=VIDEO_ID` and automate playback with Siri, Spotlight, Raycast, or Alfred.

## Requirements

- macOS 15.4 or later
- macOS 26.0 or later for Apple Intelligence
- Google account for YouTube Music and YouTube personalization (downloaded music plays offline without sign-in)

## Installation

1. Open the [Actions](https://github.com/openthot/kaset-pro/actions) tab and select the latest **Dev Build** workflow run, or check [Releases](https://github.com/openthot/kaset-pro/releases).
2. Download the `kaset-dev` artifact and open `kaset-dev.dmg`.
3. Drag `Kaset.app` into your `Applications` folder.

### Opening the app for the first time

Dev builds are ad-hoc signed rather than notarized by Apple, so macOS warns on first launch. Use one of these steps once:

1. Try to open Kaset, click **Done**, open **System Settings**, go to **Privacy & Security**, and click **Open Anyway**.
2. Or run this command in Terminal:

   ```bash
   xattr -dr com.apple.quarantine /Applications/Kaset.app
   ```

## Building from source

Building Kaset Pro requires Xcode on macOS 15.4 or later:

```bash
swift test --skip KasetUITests --no-parallel
./Scripts/build-app.sh release
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for architecture notes and coding rules.

## Credits

Kaset Pro is a fork of [sozercan/kaset](https://github.com/sozercan/kaset). All core architecture, YouTube Music and YouTube API clients, UI design, equalizer, lyrics, and macOS integrations were created by [Sertaç Özercan](https://github.com/sozercan) and the [Kaset contributors](https://github.com/sozercan/kaset/graphs/contributors).

## Disclaimer

Kaset Pro is an unofficial application and is not affiliated with YouTube or Google Inc. "YouTube", "YouTube Music", and the "YouTube Logo" are registered trademarks of Google Inc.
