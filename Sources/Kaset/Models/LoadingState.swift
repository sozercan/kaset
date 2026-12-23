import Foundation

enum LoadingState {
    case idle
    case loading
    case loaded
    case loadingMore
    case error(LoadingError)
}

enum Loadable<Value> {
    case idle
    case loading
    case loaded(Value)
    case loadingMore(Value)
    case failed(LoadingError)

    var value: Value? {
        switch self {
        case let .loaded(value), let .loadingMore(value): value
        case .idle, .loading, .failed: nil
        }
    }

    var state: LoadingState {
        switch self {
        case .idle: .idle
        case .loading: .loading
        case .loaded: .loaded
        case .loadingMore: .loadingMore
        case let .failed(error): .error(error)
        }
    }

    init(failure error: any Error) {
        self = error is CancellationError ? .idle : .failed(LoadingError(from: error))
    }

    func map<Mapped>(_ transform: (Value) -> Mapped) -> Loadable<Mapped> {
        switch self {
        case .idle: .idle
        case .loading: .loading
        case let .loaded(value): .loaded(transform(value))
        case let .loadingMore(value): .loadingMore(transform(value))
        case let .failed(error): .failed(error)
        }
    }

    mutating func update(_ change: (inout Value) -> Void) {
        self = self.map { value in
            var changed = value
            change(&changed)
            return changed
        }
    }
}

extension Loadable: Sendable where Value: Sendable {}

struct LoadingError {
    let title: String
    let message: String
    let isRetryable: Bool
    let underlyingError: (any Error)?

    init(from error: any Error) {
        if let ytError = error as? YTMusicError {
            self.title = ytError.userFriendlyTitle
            self.message = ytError.userFriendlyMessage
            self.isRetryable = ytError.isRetryable
            self.underlyingError = ytError
        } else if (error as NSError).domain == NSURLErrorDomain {
            self.title = "Connection Error"
            self.message = "Unable to connect. Please check your internet connection."
            self.isRetryable = true
            self.underlyingError = error
        } else {
            self.title = "Error"
            self.message = error.localizedDescription
            self.isRetryable = true
            self.underlyingError = error
        }
    }

    init(message: String, isRetryable: Bool = true) {
        self.title = "Error"
        self.message = message
        self.isRetryable = isRetryable
        self.underlyingError = nil
    }

    init(title: String, message: String, isRetryable: Bool = true) {
        self.title = title
        self.message = message
        self.isRetryable = isRetryable
        self.underlyingError = nil
    }
}

extension LoadingState: Equatable {
    static func == (lhs: LoadingState, rhs: LoadingState) -> Bool {
        switch (lhs, rhs) {
        case (.idle, .idle), (.loading, .loading), (.loaded, .loaded), (.loadingMore, .loadingMore):
            true
        case let (.error(lhsError), .error(rhsError)):
            lhsError.message == rhsError.message
        default:
            false
        }
    }
}
