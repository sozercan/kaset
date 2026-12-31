import CoreAudio
import Testing
@testable import Kaset

@Suite(.tags(.service))
struct ProcessTapTests {
    @Test("Only WebKit processes provably owned by Kaset are tapped", arguments: [
        (ProcessTap.Candidate(objectID: 1, pid: 201, parentPID: 42, names: []), true),
        (ProcessTap.Candidate(objectID: 2, pid: 301, parentPID: -1, names: []), true),
        (ProcessTap.Candidate(objectID: 3, pid: 501, parentPID: -1, names: ["Kaset Web Content"]), true),
        (ProcessTap.Candidate(objectID: 4, pid: 601, parentPID: -1, names: ["Safari Networking", "kaset Networking"]), true),
        (ProcessTap.Candidate(objectID: 5, pid: 401, parentPID: 999, names: ["Safari Web Content"]), false),
        (ProcessTap.Candidate(objectID: 6, pid: -1, parentPID: 42, names: []), false),
    ])
    func ownership(candidate: ProcessTap.Candidate, owned: Bool) {
        let result = ProcessTap.owned([candidate], ourPID: 42, childPIDs: [301], hostNames: ["Kaset"])
        #expect(result == (owned ? [candidate.objectID] : []))
    }
}
