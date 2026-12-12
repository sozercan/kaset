# ADR-0044: Share Artwork Downloads Without Serializing Decodes

## Status

Accepted

## Context

Kaset displays the same artwork in small cards and larger playback surfaces. URL-only decoded caching lets a small prefetch make larger artwork blurry. Serializing disk reads and ImageIO decoding on the cache actor also delays visible cards during scrolling.

## Decision

- Store raw downloads per URL, but key decoded images and in-flight decode tasks by URL and requested size. Register the size-specific task before the first suspension so prefetch and display share work. Different sizes reuse raw bytes but decode separately; requested dimensions are in display points and downsampling accounts for display scale.
- Allow AppKit cells to check the thread-safe in-memory cache synchronously without hopping to the actor. Do disk reads and decoding off the actor so visible cards can decode in parallel. Bound prefetch concurrency and retain structured cancellation when the owning view disappears.
- Derive artwork palettes from the size-keyed image cache instead of caching them separately; sampling an 8×8 image is cheaper than a second cache. Sample a small image off the main actor and favor saturated pixels while excluding near-black and near-white samples. This keeps detail-accent extraction inexpensive and avoids sampling neutral borders as the dominant color.
- Trim the disk cache to its cap once per launch, in one background directory pass, instead of tracking its size on every write. Cache reads do not change file modification dates, so eviction is by oldest write, not by least recent read. Memory pressure eviction is left to `NSCache`.

## Consequences

Artwork stays sharp across sizes without duplicate downloads. Rebuilding AppKit cells on the scroll path can use existing images without blocking on disk. The disk cache can exceed its cap during a long session; the next launch trims it.
