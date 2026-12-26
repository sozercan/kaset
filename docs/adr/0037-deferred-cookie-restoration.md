# ADR-0037: Deferred cookie restoration

## Status

Accepted, amended by [ADR-0066](0066-acting-principal.md)

## Context

WebKit can retain a valid Google session when the native cookie archive is
missing. Archive storage or its restore policy can also be temporarily
unreadable. Treating these states as failed cleanup makes a storage retry erase
the session. Allowing backups during that delay can overwrite the retained
archive with an older live cookie jar.

## Decision

Startup restoration returns `ready`, `unavailable`, or `failed`.
`unavailable` preserves both stores and blocks authentication, login WebView
creation, and cookie backups. Retry joins one restoration task and reads the
policy and archive again. Only `failed` requires the existing cleanup flow.
Explicit sign-out still fences pending restoration and invalidates both stores.

An allowed policy with no archive preserves the live WebKit session. A denied
policy clears it. A readable archive remains authoritative, and invalid archive
contents retain the existing quarantine behavior.

A partial Google session without a primary YouTube authentication cookie can
start login. Rollback restores the live Google and YouTube cookies captured
before login and leaves the archive untouched (ADR-0041).

The root task follows startup readiness and authentication state and owns account
loading for startup, sign-in, and recovery. Unavailable storage and pending
authentication checks defer playback cleanup, preserving the saved queue and
current track throughout recovery. Resolving storage restarts startup even when
authentication remains logged out. Saves and data-store reloads preserve the
restored queue's guest or personal ownership until startup cleanup decides which
session to retain. A queue that belongs to a Google user survives only that
user signing back in (ADR-0066). Legacy sessions without an ownership marker
remain private.
Explicit sign-out clears either kind of queue.

Recovery status and authentication publish together. The window keeps playback
hidden and offers a recovery entry point while restoration is unresolved. The
recovery sheet offers Retry and an explicit Sign Out to discard the saved session.
Sign Out cancels the pending authentication check synchronously when clicked,
before scheduling asynchronous sign-out. Cancelled status callers cannot start
another recovery check. A failed sign-out write leaves recovery and the failure
alert available for another attempt.

Initializing or active-login tasks cannot continue into playback cleanup.
Cancelling an early sign-in resumes the status check; its resolved state starts
the task that performs cleanup and account loading. Recovery state lives in the
authentication phase itself, so Retry works without holding a login attempt.

## Consequences

Temporary storage failures keep a recoverable session intact across repeated
sign-in attempts. Authentication stays unavailable until a storage read succeeds
or the user explicitly signs out. Observer and forced backups share the same
restoration gate so neither can replace an archive before that decision.
