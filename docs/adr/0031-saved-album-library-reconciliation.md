# ADR-0031: Saved-Album Library Identity and Reconciliation

## Status

Accepted

## Context

YouTube Music represents one saved album with two distinct identifiers:

- an `MPRE...` browse ID for album detail navigation; and
- an `OLAK...` playlist ID for add/remove Library mutations.

Library responses are also eventually consistent. A successful mutation may not
appear in `FEmusic_liked_albums` immediately, while the Library landing page
contains only a non-authoritative preview. Saved-album responses can span grid
or shelf renderers, multiple continuation chains, and partially understood
response shapes.

Treating every refresh as authoritative causes visible albums to disappear or
reappear while the backend converges. Treating `MPRE...` and `OLAK...` as the
same interchangeable identifier can also break either navigation or mutation.
Account switches add another boundary: delayed mutation or reconciliation work
from one account must never update the next account's Library.

## Decision

Saved albums use an explicit identity and reconciliation model:

1. `Album.id` preserves the canonical `MPRE...` browse identity whenever one is
   available. `Album.libraryTargetId` stores the distinct `OLAK...` mutation
   target.
2. Album equality for Library reconciliation accepts either identity, but model
   merges preserve the canonical browse ID and only merge `OLAK...` values into
   the mutation-target field.
3. Dedicated saved-album fetches are classified by provenance:
   - `.dedicated` for complete, recognized results, including a recognized empty
     collection;
   - `.partial` when pagination fails, repeats, or contains unreadable response
     shapes; and
   - `.landingFallback` when the dedicated endpoint fails.
4. Same-account `.partial` and `.landingFallback` snapshots cannot replace a
   stronger existing album snapshot. Partial data may enrich or append albums,
   while pending optimistic additions and removals remain applied.
5. Each `LibraryViewModel` keeps one `OptimisticOverlay` per content kind: an
   ordered list of `.added(item)` / `.removed(keys)` changes matched by identity
   keys (both `MPRE...` and `OLAK...` for albums). The visible list is the
   backend snapshot with the overlay applied, and an authoritative refresh drops
   every change the backend already reflects. `LibraryMutationActions` rejects a
   second mutation for the same item while one is in flight, applies the overlay
   to every registered Library model through `LibraryMutationBroadcaster`, and
   schedules one delayed refresh after the request succeeds. Account/auth
   services call `beginAccountBoundary()`, which cancels every tracked request
   and the pending refresh and rejects new mutations until the boundary closes;
   `awaitAccountBoundaryDrain()` waits for the cancelled work to unwind before
   session cookies or guest mode change. Library snapshots use `AccountService.currentAccountScopeID`,
   an opaque scope derived from the authenticated Google owner and selected
   YouTube identity (with an authentication-generation fallback until the owner
   is resolved). Promoting that provisional scope to a durable owner keeps the
   initially-issued in-memory identifier stable. A known owner conflict rotates
   the provisional scope and rotates again when an owner is resolved, preventing
   ambiguous-session data from joining either owner. Switching between primary
   Google accounts is therefore an account boundary too, and a scope change
   resets the Library model's content and overlays.
6. The UI disables a mutation control only until the server accepts the
   mutation and the optimistic state is applied. Delayed backend reconciliation
   continues without keeping the control disabled.
7. Cancellation is propagated through initial and continuation requests rather
   than converted into fallback or partial success.

WebViews remain limited to authentication and DRM playback. Album Library data
and mutations continue to use `YTMusicClient` API calls.

## Consequences

- Album tiles navigate with stable `MPRE...` IDs while mutations use the correct
  `OLAK...` targets.
- Temporary endpoint failures or incomplete pagination no longer erase a
  previously complete same-account album collection.
- A genuinely empty dedicated response still clears stale albums.
- A repeated mutation for an item that is still in flight is rejected rather
  than queued; the latest overlay change for an identity wins.
- Account switches and view-model replacement cancel stale mutation work before
  it can update the next account.
- Reconciliation needs no counters or generations: task cancellation fences
  account boundaries, and a change leaves the overlay the first time an
  authoritative snapshot reflects it.
