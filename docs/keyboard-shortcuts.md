# Keyboard Shortcuts

Kaset provides keyboard control for playback and navigation while preserving standard macOS window shortcuts.

## Playback

| Shortcut | Action                              |
| -------- | ----------------------------------- |
| `Space`  | Play / Pause                        |
| `⌘→`     | Next track                          |
| `⌘←`     | Previous track                      |
| `⌘↑`     | Volume up                           |
| `⌘↓`     | Volume down                         |
| `⌘S`     | Toggle shuffle (off/on; the player-bar control also cycles to Smart Shuffle) |
| `⌘R`     | Cycle repeat mode (Off → All → One) |
| `⌘L`     | Show or hide lyrics (YouTube Music) |
| `⇧⌘V`    | Show or hide the video window (YouTube Music) |
| `⇧⌘M`    | Switch to Mini Player               |
| `Esc`    | Close the full screen Now Playing view |

Mute is still available from the Playback menu and AppleScript, but Kaset intentionally does not assign a default mute shortcut so the native macOS minimize shortcut (`⌘M`) continues to work.

Scroll vertically over the volume button to adjust the level, or Option-click it to mute or unmute without opening the slider. These gestures work in the main player and the mini-player. In fullscreen Now Playing, scroll over the volume slider or speaker button to adjust the level.

`Space` also toggles playback while the sidebar or the queue panel has focus in the main window. It still types a space in text fields, and a focused button or card keeps `Space` for activation.

Playback shortcuts are source-aware where both sources implement an equivalent action: play/pause, skip, seek, and volume route to regular YouTube when a YouTube video was the last active playback source. Shuffle, repeat, queue, and lyrics remain YouTube Music concepts.

## Navigation

| Shortcut | Action           |
| -------- | ---------------- |
| `⌘1`     | Go to Home       |
| `⌘2`     | Go to Explore    |
| `⌘3`     | Go to Library    |
| `⌘0`     | Bring the main window forward |
| `⌘[`     | Back in the current section |
| `⌘]`     | Forward in the current section |
| `⌘F`     | Go to Search     |
| `⌘K`     | Open Command Bar |
| `⇧⌘R`    | Refresh Home suggestions |
| `⇧⌘Y`    | Switch source (YouTube Music ⟷ YouTube) |

Navigation shortcuts route to the active source's equivalent destination:
in YouTube mode, `⌘1`/`⌘2`/`⌘F` go to the YouTube Home/Explore/Search
surfaces and `⌘3` goes to Playlists.
`⇧⌘R` refreshes the active source's Home feed and bypasses its cached suggestions.

On a trackpad, swipe right to go back a page, as in a browser. The gesture
follows "Swipe between pages" in System Settings → Trackpad (two or three
fingers) and can be turned off in Settings → General → Swipe to Go Back.

With a multi-button mouse, the standard Back (button 4 / index 3) and Forward
(button 5 / index 4) thumb buttons navigate backward and forward within the
active section's navigation history across both YouTube Music and YouTube,
anywhere in the window. Forward history is populated whenever you go back via
the mouse Back button, trackpad swipe, toolbar Back button, or View → Back (`⌘[`), and clears when
you open a new destination.

With macOS Keyboard navigation enabled, `Tab` moves between shelf cards and each
song's Like/Unlike control. `⇧Tab` moves in reverse. `Return` or `Space` activates
the focused card or toggles the focused Like/Unlike control.

On a YouTube video, `F` or double-clicking the video toggles Kaset's full screen
player, the same as the player bar's full screen button.

With **Show Controls on Video** on (Settings → YouTube), any key press outside a
text field reveals the watch page's on-video controls for a few seconds. With
Keyboard navigation enabled, `Tab` keeps them up so focus can move into them,
until the pointer moves over the video again.
