import Foundation

@MainActor
final class ToolApprovalContinuationBox {
    private var continuation: CheckedContinuation<Bool, Never>?
    private var resolvedValue: Bool?
    var onResolve: ((Bool) -> Void)?

    func install(_ continuation: CheckedContinuation<Bool, Never>) {
        if let resolvedValue {
            continuation.resume(returning: resolvedValue)
        } else {
            self.continuation = continuation
        }
    }

    func resolve(_ value: Bool) {
        guard resolvedValue == nil else { return }
        resolvedValue = value
        let continuation = self.continuation
        self.continuation = nil
        continuation?.resume(returning: value)
        onResolve?(value)
    }
}
