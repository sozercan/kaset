import Foundation
import Testing
@testable import APIExplorer

@Suite("API Explorer queue probe privacy")
struct QueueTests {
    private static let response = """
    {
      "test-private-response-key": "test-private-response-value",
      "contents": {"singleColumnMusicWatchNextResultsRenderer": {"tabbedRenderer": {"watchNextTabbedResultsRenderer": {"tabs": [
        {"tabRenderer": {"content": {"musicQueueRenderer": {"content": {"playlistPanelRenderer": {
          "contents": [
            {"playlistPanelVideoRenderer": {"videoId": "test-seed-video", "title": {"runs": [{"text": "test-private-title"}]}}},
            {"playlistPanelVideoWrapperRenderer": {"primaryRenderer": {"playlistPanelVideoRenderer": {"videoId": "test-second-video"}}}},
            {"playlistPanelVideoRenderer": {"videoId": "test-seed-video"}},
            {"playlistPanelVideoRenderer": {"title": "test-unplayable-title"}}
          ],
          "continuations": [{"nextRadioContinuationData": {"continuation": "test-private-continuation"}}]
        }}}}}}
      ]}}}},
      "playerOverlays": {"playerOverlayRenderer": {"autoplay": {"playerOverlayAutoplayRenderer": {
        "item": {"compactVideoRenderer": {"videoId": "test-autoplay-video"}}
      }}}},
      "privateFields": {"videoId": "test-private-video", "numericIdentifier": 424242, "selected": true}
    }
    """

    @Test("Queue summary reports structure without identifiers or text")
    func summaryHidesValues() throws {
        let summary = try Queue.summary(JSON(data: Data(Self.response.utf8)), seed: "test-seed-video")
        #expect(summary.contains("Parsed songs: 3"))
        #expect(summary.contains("Seed positions: 0, 2"))
        #expect(summary.contains("Has autoplay overlay: yes"))
        #expect(summary.contains("Has continuation: yes"))
        #expect(!summary.contains("test-"))
    }

    @Test("Sanitized responses keep diagnostic keys and redact every value and unknown key")
    func sanitizedResponseHidesValues() throws {
        let sanitized = try Queue.sanitized(JSON(data: Data(Self.response.utf8))).data(pretty: true)
        let text = try #require(String(bytes: sanitized, encoding: .utf8))
        #expect(text.contains("\"playlistPanelRenderer\""))
        #expect(text.contains("\"videoId\""))
        #expect(!text.contains("test-"))
        #expect(!text.contains("424242"))
    }

    @Test("Saved sanitized output replaces the target with an owner-only regular file")
    func savedOutputIsPrivate() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "QueueTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appending(path: "queue.json")
        #expect(FileManager.default.createFile(atPath: output.path, contents: Data("old".utf8), attributes: [.posixPermissions: 0o644]))
        let sanitized = try Queue.sanitized(JSON(data: Data(Self.response.utf8))).data(pretty: true)

        try PrivateFile.write(sanitized, to: output.path)

        let attributes = try FileManager.default.attributesOfItem(atPath: output.path)
        #expect(attributes[.type] as? FileAttributeType == .typeRegular)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        #expect(try Data(contentsOf: output) == sanitized)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["queue.json"])
    }
}
