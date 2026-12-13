import SwiftUI

struct ErrorView: View {
    let title: String
    let message: String
    let isRetryable: Bool
    let retryAction: (() -> Void)?

    init(title: String = String(localized: "Unable to load content"), message: String, isRetryable: Bool = true, retryAction: (() -> Void)? = nil) {
        self.title = title
        self.message = message
        self.isRetryable = isRetryable
        self.retryAction = retryAction
    }

    init(error: LoadingError, retryAction: (() -> Void)? = nil) {
        self.init(title: error.title, message: error.message, isRetryable: error.isRetryable, retryAction: retryAction)
    }

    static func offline(retry: @escaping () -> Void) -> ErrorView {
        ErrorView(
            title: String(localized: "No Connection"),
            message: String(localized: "Please check your internet connection and try again."),
            retryAction: retry
        )
    }

    var body: some View {
        ContentUnavailableView {
            Label(self.title, systemImage: "exclamationmark.triangle")
        } description: {
            Text(self.message)
        } actions: {
            if self.isRetryable, let retryAction {
                Button(String(localized: "Try Again"), action: retryAction)
                    .compatGlassProminentButton()
            }
        }
    }
}
