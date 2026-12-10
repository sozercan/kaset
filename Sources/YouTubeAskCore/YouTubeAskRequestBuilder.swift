import Foundation

package enum YouTubeAskRequestBuilder {
    package static func makePanelBootstrapBody(command: YouTubeAskOpaqueCommand) -> Data {
        self.encode(Body(continuation: command.continuation, formData: nil))
    }

    package static func makeDirectChipBody(command: YouTubeAskOpaqueCommand, clientMessageID: String) throws -> Data {
        try self.validate(clientMessageID: clientMessageID)
        let composer = Composer(clientMessageId: clientMessageID, playerOffsetMs: nil, userInputText: nil)
        return Self.encode(Body(continuation: command.continuation, formData: FormData(inputComposerFormData: composer)))
    }

    package static func makeFreeTextBody(
        command: YouTubeAskOpaqueCommand,
        clientMessageID: String,
        userInputText: String,
        playerOffsetMilliseconds: Int64
    ) throws -> Data {
        try self.validate(clientMessageID: clientMessageID)
        let input = userInputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty,
              input.count <= YouTubeAskLimits.maximumUserInputCharacters,
              input.utf8.count <= YouTubeAskLimits.maximumUserInputBytes
        else { throw YouTubeAskCoreError.invalidUserInput }
        guard command.clickTrackingParams != nil else { throw YouTubeAskCoreError.missingFreeTextCommandContext }
        let composer = Composer(
            clientMessageId: clientMessageID,
            playerOffsetMs: String(max(0, playerOffsetMilliseconds)),
            userInputText: input
        )
        let data = Self.encode(Body(continuation: command.continuation, formData: FormData(inputComposerFormData: composer)))
        try Self.validateRequestBodySize(data)
        return data
    }

    package static func makeFreeTextClickTrackingContext(command: YouTubeAskOpaqueCommand) throws -> Data {
        guard let clickTrackingParams = command.clickTrackingParams else {
            throw YouTubeAskCoreError.missingFreeTextCommandContext
        }
        return Self.encode(["clickTracking": ["clickTrackingParams": clickTrackingParams]])
    }

    package static func validateRequestBodySize(_ data: Data) throws {
        guard data.count <= YouTubeAskLimits.maximumRequestBodyBytes else { throw YouTubeAskCoreError.requestTooLarge }
    }

    private static func validate(clientMessageID: String) throws {
        let prefix = "youchat-"
        let digits = clientMessageID.utf8.dropFirst(prefix.utf8.count)
        guard clientMessageID.utf8.count <= 64, clientMessageID.hasPrefix(prefix), !digits.isEmpty,
              digits.allSatisfy({ (UInt8(ascii: "0") ... UInt8(ascii: "9")).contains($0) })
        else { throw YouTubeAskCoreError.invalidClientMessageID }
    }

    private static func encode(_ value: some Encodable) -> Data {
        do {
            return try JSONEncoder().encode(value)
        } catch {
            preconditionFailure("Could not encode a fixed YouTube Ask request body")
        }
    }

    private struct Body: Encodable {
        let continuation: String
        let formData: FormData?
    }

    private struct FormData: Encodable {
        let inputComposerFormData: Composer
    }

    private struct Composer: Encodable {
        let clientMessageId: String
        let playerOffsetMs: String?
        let userInputText: String?
    }
}
