import Foundation
import Testing
@testable import ClockSetter

@MainActor
@Suite("Saved clocks")
struct ClockStoreTests {
    let defaults = UserDefaults(suiteName: "ClockStoreTests-\(UUID().uuidString)")!
    let first = UUID()
    let second = UUID()

    @Test func addRenameRemove() {
        let store = ClockStore(defaults: defaults)
        store.add(id: first, name: "  Kitchen ", mac: "A4:C1:38:11:22:33")
        store.add(id: second, name: "Bedroom", mac: "A4:C1:38:44:55:66")
        #expect(store.clocks.map(\.name) == ["Kitchen", "Bedroom"])

        store.rename(first, to: "Kitchen clock")
        store.rename(second, to: "   ")   // ignored
        #expect(store.clocks.map(\.name) == ["Kitchen clock", "Bedroom"])

        store.remove(first)
        #expect(store.clocks.map(\.id) == [second])
    }

    @Test func emptyNameFallsBackToAddress() {
        let store = ClockStore(defaults: defaults)
        store.add(id: first, name: "", mac: "A4:C1:38:11:22:33")
        store.add(id: second, name: " ", mac: nil)
        #expect(store.clocks.map(\.name) == ["Clock …22:33", "Clock 2"])
        #expect(store.clocks[0].shortAddress == "…22:33")
    }

    @Test func addingTheSameClockTwiceIsIgnored() {
        let store = ClockStore(defaults: defaults)
        store.add(id: first, name: "One", mac: nil)
        store.add(id: first, name: "Two", mac: nil)
        #expect(store.clocks.map(\.name) == ["One"])
    }

    @Test func survivesRestart() {
        let store = ClockStore(defaults: defaults)
        store.add(id: first, name: "Kitchen", mac: "A4:C1:38:11:22:33")
        store.add(id: second, name: "Bedroom", mac: nil)
        store.move(fromOffsets: [1], toOffset: 0)
        let result = SyncResult(date: Date(timeIntervalSince1970: 1_796_499_325), driftBefore: -192, battery: 87)
        store.recordSync(first, result)

        let reopened = ClockStore(defaults: defaults)
        #expect(reopened.clocks.map(\.name) == ["Bedroom", "Kitchen"])
        #expect(reopened.clock(first)?.lastSync == result)
        #expect(reopened.clock(first)?.mac == "A4:C1:38:11:22:33")
    }
}

@Suite("Sync texts")
struct SyncTextTests {

    @Test func summary() {
        let date = Date(timeIntervalSince1970: 0)
        #expect(ClockFormatting.syncSummary(SyncResult(date: date, driftBefore: -192, battery: 87))
                == "Synced · was 3 min 12 s slow · battery 87 %")
        #expect(ClockFormatting.syncSummary(SyncResult(date: date, driftBefore: 0.4, battery: nil))
                == "Synced · was in sync")
    }

    @Test func when() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let now = Date(timeIntervalSince1970: 1_796_499_325)   // 5 Dec 2026, 20:35:25 in Berlin
        #expect(ClockFormatting.when(now.addingTimeInterval(-3600), now: now, calendar: calendar) == "today at 19:35")
        #expect(ClockFormatting.when(now.addingTimeInterval(-86_400), now: now, calendar: calendar) == "yesterday at 20:35")
        #expect(ClockFormatting.when(now.addingTimeInterval(-2 * 86_400), now: now, calendar: calendar) == "on 3 Dec at 20:35")
        #expect(ClockFormatting.when(now.addingTimeInterval(-365 * 86_400), now: now, calendar: calendar) == "on 5 Dec 2025 at 20:35")
    }
}
