import AppKit
import Testing
@testable import Kaset

@Suite("App delegate URL delivery", .serialized)
@MainActor
struct AppDelegateOpenURLTests {
    @Test("URLs queue until a handler is installed, then deliver once in arrival order")
    func queuedThenImmediateDelivery() throws {
        let delegate = AppDelegate()
        var delivered: [URL] = []
        let first = try #require(URL(string: "kaset://play?v=first"))
        let second = try #require(URL(string: "kaset://play?v=second"))
        let third = try #require(URL(string: "kaset://play?v=third"))

        delegate.application(NSApplication.shared, open: [first])
        delegate.application(NSApplication.shared, open: [second])
        #expect(delivered.isEmpty)

        delegate.urlHandler = { delivered.append($0) }
        #expect(delivered == [first, second])

        delegate.urlHandler = { delivered.append($0) }
        #expect(delivered == [first, second])

        delegate.application(NSApplication.shared, open: [third])
        #expect(delivered == [first, second, third])
    }

    @Test("URL Apple events are delivered through the same queue")
    func getURLEventDelivers() throws {
        let delegate = AppDelegate()
        var delivered: [URL] = []
        let album = try #require(URL(string: "kaset://album?id=MPREb_mock"))
        let artist = try #require(URL(string: "kaset://artist?id=UCmock"))

        delegate.handleGetURLEvent(Self.getURLEvent(album.absoluteString), withReplyEvent: .null())
        #expect(delivered.isEmpty)

        delegate.urlHandler = { delivered.append($0) }
        #expect(delivered == [album])

        delegate.handleGetURLEvent(Self.getURLEvent(artist.absoluteString), withReplyEvent: .null())
        #expect(delivered == [album, artist])
    }

    @Test("URL Apple events without a URL are ignored")
    func getURLEventWithoutURLIsIgnored() {
        let delegate = AppDelegate()
        var delivered: [URL] = []
        delegate.urlHandler = { delivered.append($0) }

        delegate.handleGetURLEvent(Self.getURLEvent(nil), withReplyEvent: .null())
        delegate.handleGetURLEvent(Self.getURLEvent(""), withReplyEvent: .null())
        #expect(delivered.isEmpty)
    }

    private static func getURLEvent(_ value: String?) -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kInternetEventClass),
            eventID: AEEventID(kAEGetURL),
            targetDescriptor: nil,
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        if let value {
            event.setParam(NSAppleEventDescriptor(string: value), forKeyword: AEKeyword(keyDirectObject))
        }
        return event
    }
}
