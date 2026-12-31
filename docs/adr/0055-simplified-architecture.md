# ADR-0055: Simplified architecture

## Status

Accepted

## Context

Kaset grew to about 110k lines of app code and 100k lines of tests. Most of that volume came from a
few repeated patterns rather than from features:

- Response parsing walked `[String: Any]` with chains of `as?` casts (about 1,500 sites).
- Staleness was guarded with generation, epoch, and sequence counters (about 2,500 mentions) instead
  of cancelling the work that became stale.
- `YTMusicClient` stored pagination tokens internally and exposed them as `getX`,
  `getXContinuation`, and `hasMoreX` triples, plus generation guards for account switches.
- Services tracked their state as clusters of independent booleans and optionals that admitted
  impossible combinations.
- Each service had a protocol with one production conformer, mirrored by large hand-written mocks.
- Large types were split into many `+Extension` files, which hid god objects instead of dividing
  responsibility.

## Decision

- Parse responses through the `JSON` enum (`Utilities/JSON.swift`). Paths return `.null` when
  missing, so lookups chain without casts.
- Return pagination to the caller as `Page<Item>` with an explicit `next` token. Clients hold no
  pagination state.
- Model state as discriminated unions: a value that exists only in one state is an associated value
  of that case, not a sibling optional.
- Replace staleness counters with structured concurrency: cancel the owning `Task`, or compare the
  identity of the value the work was started for.
- Keep a protocol only at a real seam (network transport, WebView bridge, system services). Test
  through those seams with fixtures instead of mocking whole services.
- Keep one type per responsibility in one file. Do not split a type across extension files to stay
  under length limits.
- Enforce these rules with SwiftLint: small function, closure, type, and file budgets, low
  cyclomatic complexity, no force unwrapping, no optional Booleans or collections, no lint
  suppression, no untyped JSON, no unchecked concurrency, and no counter bumps. There is no
  baseline; Apple-API boundaries whose signatures force a violation are exempted by path in
  `.swiftlint.yml`.

## Consequences

Features stay as they are. Code that cannot meet the budgets is restructured rather than suppressed.
Tests target public behavior at the seams above, so tests that pinned removed internals are deleted
rather than ported.
