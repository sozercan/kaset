# ADR-0011: Scrobbling Support (Last.fm, ListenBrainz)

## Status

Accepted

## Context

Kaset currently has no way to report listening activity to external services. Users who use Last.fm for tracking their music history cannot get scrobbles from Kaset. Adding scrobbling support requires:

1. **API key security** — Last.fm API requires a shared secret for signing requests. Embedding secrets in the app binary is a security risk.
2. **Offline resilience** — Scrobbles should survive app crashes and network outages.
3. **Accurate play tracking** — Only tracks that meet listening thresholds should be scrobbled (pauses and seeks must not inflate play time).
4. **Extensibility** — Future services (ListenBrainz, Libre.fm) should be easy to add.

## Decision

### Architecture

Implement scrobbling with three layers:

1. **`ScrobbleServiceProtocol`** — A protocol that defines the contract for any scrobbling backend (authenticate, restore session, now playing, scrobble). `LastFMService` and `ListenBrainzService` conform to it.

2. **`ScrobblingCoordinator`** — An `@MainActor @Observable` service that observes `PlayerService`, records each track's playback as a history of played spans and seeks (`PlaybackHistory`), and recomputes the scrobbles owed from that history: one per qualifying play for a regular track, or one per qualifying entry credit for a mix. Each scrobble has a stable key, so recomputing never enqueues a play twice.

3. **`ScrobbleQueue`** — A persistent JSON queue (`~/Library/Application Support/Kaset/scrobble-queue.json`) that ensures every scrobble is written to disk before network submission.

### Cloudflare Worker Proxy

A lightweight Cloudflare Worker proxies all Last.fm API calls:
- The app sends unsigned JSON requests to the Worker
- The Worker adds `api_key` and computes `api_sig` (MD5 of sorted params + shared secret)
- The Worker requests JSON with `format=json` but excludes `format` from the signature, as required by the Last.fm signing protocol.
- Batch scrobbles use Last.fm's indexed parameter names (for example, `artist[0]`) and include at most 50 tracks.
- The Worker forwards signed requests to `ws.audioscrobbler.com/2.0/`
- API key and shared secret live **only** in the Worker's environment variables — never in the app binary

This means the app only needs to know the Worker URL. Even if discovered, callers can only scrobble (no destructive actions).

### ListenBrainz

ListenBrainz needs no shared secret, so `ListenBrainzService` calls `api.listenbrainz.org` directly instead of going through the Worker. The user copies a token from their ListenBrainz settings page into Kaset, which checks it with `GET /1/validate-token`. `TokenScrobbleServiceProtocol` marks services that connect this way so Settings can show a token field.

Listens go to `POST /1/submit-listens`. The endpoint refuses a whole batch when one listen is invalid, so a refused batch is halved until the invalid listen is isolated. That listen is reported as permanently rejected and is not retried.

Requests are spaced at least one second apart and wait out the server's rate-limit window, as the API requires. Video links are left out because ListenBrainz history is public and a played video may be unlisted.

### Delivery to Several Services

The queue records the services that were turned on and connected (or waiting to reconnect) when each scrobble was made, and drops a service from that list once it accepts or permanently rejects the scrobble. An outage at one service therefore neither loses its scrobbles nor sends duplicates to the others, and turning on a new service never sends it older listens. Queue files written before this was tracked load as Last.fm scrobbles. A service whose token was refused shows the error in Settings, and its scrobbles wait for reconnection. Destinations are services, not accounts, so scrobbles still pending when the user switches accounts go to the new account.

### Scrobble Threshold

A track is scrobbled when accumulated play time reaches **50% of duration** or **240 seconds**, whichever comes first. These values are configurable in Settings. Accumulated play time only counts actual playback (pauses and seeks do not inflate the counter).

### Mix Tracks

Mix scrobbling needs at least three entries and either explicit description tracklist intent or structured artist/title labels on at least half the entries. That keeps generic intro, verse, and podcast-navigation chapters from being submitted as songs. Split labels on a spaced ASCII hyphen or a typographic dash, not a bare ASCII hyphen that may belong to a title such as `Part-1`. When no artist is identified, the scrobble path can fall back to the mix uploader.

An entry runs to its explicit end, the next entry, or the video's end. The latest timestamp established by a tracklist is also a lower bound for the video's duration when player metadata is not yet available. See [ADR-0029](0029-now-playing-tracklist-provider.md) for ownership of the now-playing tracklist.

### Last.fm Authentication Flow

1. App requests an auth token from the Worker (`GET /auth/token`)
2. App opens Last.fm authorization URL in browser
3. App polls the Worker (`GET /auth/session?token=X`) every 2s for up to 120s
4. On success, session key and username are stored in Keychain

### Credential Storage

Last.fm session keys and ListenBrainz user tokens are stored in macOS Keychain using the Security framework (`kSecClassGenericPassword`), not in UserDefaults, since they are sensitive authentication tokens.

## Consequences

### Positive
- **No secrets in the binary** — API key and shared secret never ship in the app
- **Offline resilient** — Queue-first design survives crashes and restarts
- **Accurate tracking** — Accumulated play time prevents inflated scrobbles
- **Extensible** — Protocol-based design keeps each scrobbling backend self-contained
- **Testable** — `ScrobbleServiceProtocol` enables mocking; queue uses injectable directories
- **Consistent patterns** — Follows the `@MainActor @Observable` service pattern

### Negative
- **Worker dependency** — Requires a deployed Cloudflare Worker (adds operational overhead)
- **Keychain complexity** — Direct Security framework usage is more complex than UserDefaults

### Neutral
- Queue file size is negligible (each scrobble entry is ~200 bytes; 1000 pending scrobbles < 200KB)
- Scrobbles older than 14 days are automatically pruned (Last.fm rejects them anyway)
- ListenBrainz users must copy a token by hand

## References

- [Last.fm API signing protocol](https://www.last.fm/api/authspec#_8-signing-calls)
- [ListenBrainz API](https://listenbrainz.readthedocs.io/en/latest/users/api/core.html)
