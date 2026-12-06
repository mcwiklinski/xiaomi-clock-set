import Foundation

/// Turns CoreBluetooth's "start now, delegate callback later" style into `async` calls.
///
/// Each operation has a key ("read EBE0CCB7…"). `run` starts it and suspends until a delegate
/// callback calls `finish` with the same key, or until the timeout fires.
@MainActor
final class PendingOperations {
    private struct Entry {
        let token: UUID
        let continuation: CheckedContinuation<Data?, any Error>
    }

    private var entries: [String: Entry] = [:]

    func run(_ key: String, timeout: Duration = .seconds(10), start: () -> Void) async throws -> Data? {
        try await withCheckedThrowingContinuation { continuation in
            guard entries[key] == nil else {
                continuation.resume(throwing: ClockError.busy)
                return
            }
            // The token stops an old timer from cancelling a newer operation with the same key.
            let token = UUID()
            entries[key] = Entry(token: token, continuation: continuation)
            start()
            Task { [weak self] in
                try? await Task.sleep(for: timeout)
                self?.timeOut(key, token: token)
            }
        }
    }

    /// Completes the operation `key`, if it is still waiting. Extra calls are ignored.
    func finish(_ key: String, value: Data? = nil, error: (any Error)? = nil) {
        guard let entry = entries.removeValue(forKey: key) else { return }
        if let error {
            entry.continuation.resume(throwing: error)
        } else {
            entry.continuation.resume(returning: value)
        }
    }

    func failAll(_ error: any Error) {
        let all = entries
        entries.removeAll()
        for entry in all.values {
            entry.continuation.resume(throwing: error)
        }
    }

    private func timeOut(_ key: String, token: UUID) {
        guard entries[key]?.token == token else { return }
        finish(key, error: ClockError.timeout)
    }
}
