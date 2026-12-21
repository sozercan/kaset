import Observation

@MainActor
func observeChanges(_ read: @MainActor () -> Void) -> LockedCounter {
    let counter = LockedCounter()
    withObservationTracking {
        read()
    } onChange: {
        _ = counter.increment()
    }
    return counter
}
