import Foundation
import Testing
@testable import ClockSetter

/// The piece that turns CoreBluetooth callbacks into `async` calls: completion, errors,
/// timeouts, "busy", and failing everything when a connection drops.
@MainActor
@Suite("PendingOperations")
struct PendingOperationsTests {
    let operations = PendingOperations()

    /// Starts `run(key)` in a task and waits until it is registered, so the test can finish it.
    private func start(_ key: String, timeout: Duration = .seconds(5)) async -> Task<Data?, any Error> {
        let started = Flag()
        let task = Task { try await operations.run(key, timeout: timeout) { started.value = true } }
        while !started.value { await Task.yield() }
        return task
    }

    @Test func finishDeliversTheValue() async throws {
        let task = await start("read")
        operations.finish("read", value: Data([1, 2, 3]))
        #expect(try await task.value == Data([1, 2, 3]))
    }

    @Test func finishWithErrorThrows() async {
        let task = await start("write")
        operations.finish("write", error: ClockError.disconnected)
        await #expect(throws: ClockError.disconnected) { try await task.value }
    }

    @Test func noAnswerTimesOut() async {
        let task = await start("read", timeout: .milliseconds(50))
        await #expect(throws: ClockError.timeout) { try await task.value }
    }

    @Test func secondRequestWithTheSameKeyIsBusy() async throws {
        let first = await start("read")
        await #expect(throws: ClockError.busy) { try await operations.run("read") {} }
        operations.finish("read", value: Data([9]))
        #expect(try await first.value == Data([9]))
    }

    @Test func oldTimerDoesNotCancelANewerRequest() async throws {
        // First request: short timeout, answered at once. Its timer still fires later…
        let first = await start("read", timeout: .milliseconds(100))
        operations.finish("read", value: Data([1]))
        _ = try await first.value
        // …while a second request with the same key is waiting. It must not be timed out by it.
        let second = await start("read", timeout: .seconds(5))
        try await Task.sleep(for: .milliseconds(250))
        operations.finish("read", value: Data([2]))
        #expect(try await second.value == Data([2]))
    }

    @Test func failAllFailsEveryWaitingRequest() async {
        let read = await start("read")
        let write = await start("write")
        operations.failAll(ClockError.disconnected)
        await #expect(throws: ClockError.disconnected) { try await read.value }
        await #expect(throws: ClockError.disconnected) { try await write.value }
    }

    @Test func extraFinishIsIgnored() {
        operations.finish("nothing waiting", value: Data([1]))   // must not crash
    }
}

@MainActor
private final class Flag {
    var value = false
}

@Suite("Error texts")
struct ErrorTextTests {
    /// The app shows `error.localizedDescription`; for ClockError that must be our own text.
    @Test func localizedDescriptionIsOurText() {
        let error: any Error = ClockError.unreachable
        #expect(error.localizedDescription == ClockError.unreachable.errorDescription)
        #expect(error.localizedDescription.hasPrefix("Couldn't reach the clock."))
    }
}
