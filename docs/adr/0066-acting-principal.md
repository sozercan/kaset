# ADR-0066: Act as one resolved principal

## Status

Accepted. Amends ADR-0019, ADR-0024, ADR-0030, ADR-0037, and ADR-0053.

## Context

Kaset represented "who is acting" as a login flag plus an optional brand ID, read separately by each API
client, the players, the caches, and the views. A missing brand ID meant both "the primary channel" and "not
known yet", so while the account list was loading or had failed, a like or a playlist change could be sent as
the primary channel although the user had selected a brand. A failed account list stayed failed until the user
retried.

Facts that depend on the same answer were stored separately and could disagree: the cookie store playback may
use, the owner of the saved queue, and the reason the user is signed out. Pins and local YouTube searches had no
owner, so everyone who signed in on the Mac saw them.

## Decision

### One principal

`AuthService.principal` is `nobody`, `unresolved`, `failed`, or `channel`. Both API clients, the caches, likes,
favorites, the library, and playback read that value. Nothing derives the channel from an optional brand ID.

Reads keep failing open, as ADR-0019 describes. While the channel is unknown they use the login's default channel
under an `unresolved` cache scope that no channel shares.

Writes require a channel. `requireChannel()` throws `accountUnresolved` while the channel is unresolved or its
lookup failed, and views offer write actions only when `canWrite` is true. A write is bound to the principal it
started with and is cancelled if that changes before the request is sent.

A failed account list retries after 5 seconds, doubling to at most 5 minutes, until it succeeds or the login
ends. Automatic retries do not repeat the error message. A refresh that fails after a channel was resolved keeps
that channel.

### Queue ownership

A saved queue belongs to a guest, to a Google user identified by the ADR-0030 owner ID, or to a signed-in user
who is not identified yet. When a login ends, a queue without an identified user stops matching any later login.
When the next account list identifies the owner, the same user keeps the queue and another user's sign-in clears
it. A different email in the account list during one login is also a different user, and later responses without
an email still mean that user. Music that replaces a kept queue before the new login is identified belongs to the
new login. Ownership changes are saved even while Music is turned off. The persisted key and its earlier values
still decode.

### Playback cookies

`AuthService.playbackDataStore` is the only rule for which cookies playback may use: the shared store when a
personal account is active and the browser's channel was reported or verified, otherwise a cookie-free store.

### Pins and local searches

Pins and YouTube searches are stored per channel, using the ADR-0030 scope, or for the guest. Guests see no pins.
While the account list is unavailable, the scope comes from the owner proven by the saved login and the last
selected channel, so an offline launch still shows them. While the owner is unknown they are hidden and cannot be
changed.

Pins and searches saved before this change have no owner. They are given to one owner, once:

1. At the first launch with this version, Kaset records the Google users it already knew by email and whether a
   login had ever existed on this Mac.
2. If any users were recorded, only one of them can adopt the data. If none were, the first user who is identified
   adopts it.
3. The channel selected at that moment receives the data and the unowned copy is removed. Pins are first moved to
   a claim file named for that channel, so an interrupted move cannot end with someone else.
4. A guest adopts old searches only if no login ever existed. A guest never adopts pins.

With several known users the first to return receives data that another of them may have created. The old files do
not say who created them, and every one of those users could already see them.

### Sign-out reason

`AuthPhase.signedOut` and `.cleanupRequired` carry a reason: `noSession`, `byUser`, or `sessionLost`. A lost
session, or one whose storage is unreadable, keeps the user's data and asks them to sign in again. The other
reasons make the user a guest. Views and lifecycle code switch on `AuthPhase`; the three-case projection that
dropped the reason is gone.

Which account the browser session has selected is a fact about one account-list response, so it is stored with the
response, not on each account.

### Extensions

An extension has one source (a folder, a GitHub release, or an App Store copy) and one approval (needs review, or
approved and on or off). Every source shows **Review Required** until its access is approved, including an App
Store copy that Kaset turned off because an update changed its access. The JSON format is unchanged, so lists move
between versions in both directions.

## Consequences

- A user whose account list fails can browse and play, but cannot like, save, comment, or subscribe until it
  recovers.
- If the account list never includes an email for a login, the owner stays unproven. Pins and searches are then
  unavailable, as favorites already are, and data without an owner is left alone.
- Reinstalling an older version shows no pins or searches adopted by this one.

## Not decided: Google's own user ID

Kaset still identifies Google users with a local UUID tied to hashed credentials and email. The user half of
YouTube's `DATASYNC_ID` could replace it, but two things are unproven: that it is the same after a real sign-out
and sign-in, and that it differs for each Google user in one cookie jar. Until a read-only probe establishes both,
no stored ownership depends on it.

`SessionIdentitySwitch` has the same gap. When it expects the primary channel it can confirm that no brand is
selected, but not which Google user is signed in.
