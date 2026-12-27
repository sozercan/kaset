# Kaset

Native macOS client for YouTube Music and YouTube: Swift 6, SwiftUI, macOS 15.4 and later. macOS 26 features need a fallback.

- Run `Scripts/check.sh` before you finish. It formats the code, then runs the lints and unit tests CI runs. Each message says how to fix the failure.
- After you commit a non-trivial change, run `Scripts/autoreview.sh`. Check each finding against the code before you act on it.
- Ask before you run UI tests (they take over the desktop), add a dependency, or send an API request that changes account data.
- Never write real cookies, tokens, or account data anywhere, including captured responses and your own output. The repo is public.
- YouTube's responses are undocumented. Check the real request and response with `swift run api-explorer` before you change an API call or parser. Extend `Sources/APIExplorer` instead of writing one-off scripts.
- Get data from the API clients. WebViews are only for playback and sign-in.
- Measure timing and lifecycle bugs before you fix them. The sandbox silently drops `/tmp` writes and most `Logger` output, so trace to a file in `NSTemporaryDirectory()`.
