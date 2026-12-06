import Foundation

enum ClockError: LocalizedError, Equatable {
    case bluetoothUnavailable(String)
    case notFound
    case unreachable
    case connectionFailed(String?)
    case disconnected
    case cancelled
    case timeout
    case busy
    case notAClock
    case missingCharacteristic(String)
    case operationFailed(String)
    case verificationFailed(TimeInterval)

    /// Worth one more try: the clock answered but the exchange broke off.
    /// Not `.unreachable`: a clock that didn't answer for 10 s won't answer a second later either.
    var isRetryable: Bool {
        switch self {
        case .disconnected, .timeout, .connectionFailed, .operationFailed: true
        default: false
        }
    }

    var errorDescription: String? {
        switch self {
        case .bluetoothUnavailable(let message):
            message
        case .notFound:
            "This phone doesn't know this clock anymore. Remove it and add it again."
        case .unreachable:
            "Couldn't reach the clock. Make sure it's in range and not connected to another device, such as the web tool in Chrome."
        case .connectionFailed(let detail):
            "Couldn't connect to the clock" + (detail.map { ": \($0)" } ?? ".")
        case .disconnected:
            "The connection to the clock was lost."
        case .cancelled:
            "Cancelled."
        case .timeout:
            "The clock didn't respond in time. Move closer and try again."
        case .busy:
            "Another operation is still running."
        case .notAClock:
            "This device doesn't have the clock's time service, so it's probably a different Xiaomi device."
        case .missingCharacteristic(let name):
            "The clock doesn't offer its \(name) setting. Its firmware may be different."
        case .operationFailed(let message):
            message
        case .verificationFailed(let drift):
            "The clock accepted the new time, but it reads back \(ClockFormatting.drift(drift))."
        }
    }
}
