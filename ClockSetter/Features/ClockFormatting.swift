import Foundation

/// Texts shown in the UI.
///
/// Built by hand on purpose: with English as the language and another country as the region
/// (a locale like `en_US@rg=…zzzz`), the system's date formatters came out blank in the simulator.
enum ClockFormatting {

    /// "In sync", "45 s fast", "3 min 12 s slow", "1 h 2 min fast".
    static func drift(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        guard abs(total) > 1 else { return "In sync" }
        let s = abs(total)
        let hours = s / 3600, minutes = (s % 3600) / 60, secs = s % 60
        var parts: [String] = []
        if hours > 0 {
            parts.append("\(hours) h")
            if minutes > 0 { parts.append("\(minutes) min") }
        } else if minutes > 0 {
            parts.append("\(minutes) min")
            if secs > 0 { parts.append("\(secs) s") }
        } else {
            parts.append("\(secs) s")
        }
        return parts.joined(separator: " ") + (total > 0 ? " fast" : " slow")
    }

    /// "21.5 °C" or "70.7 °F".
    static func temperature(_ celsius: Double, in unit: LYWSD02.TemperatureUnit) -> String {
        switch unit {
        case .celsius: String(format: "%.1f °C", celsius)
        case .fahrenheit: String(format: "%.1f °F", celsius * 9 / 5 + 32)
        }
    }

    /// "Synced · was 3 min 12 s slow · battery 87 %"
    static func syncSummary(_ result: SyncResult) -> String {
        let drift = drift(result.driftBefore)
        var parts = ["Synced", drift == "In sync" ? "was in sync" : "was \(drift)"]
        if let battery = result.battery { parts.append("battery \(battery) %") }
        return parts.joined(separator: " · ")
    }

    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
                                 "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    /// "20:00"
    static func hourMinute(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    /// "5 Dec"
    static func shortDay(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.month, .day], from: date)
        return "\(c.day ?? 1) \(months[((c.month ?? 1) - 1) % 12])"
    }

    /// "5 Dec 20:00"
    static func dayAndTime(_ date: Date, calendar: Calendar = .current) -> String {
        "\(shortDay(date, calendar: calendar)) \(hourMinute(date, calendar: calendar))"
    }

    /// "2026-12-05 20:00" (for the CSV file)
    static func isoMinute(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return String(format: "%04d-%02d-%02d %02d:%02d",
                      c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0)
    }

    /// "today at 20:58", "yesterday at 07:05", "on 3 Dec at 20:58", "on 3 Dec 2025 at 20:58".
    static func when(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let time = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
        if calendar.isDate(date, inSameDayAs: now) {
            return "today at \(time)"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "yesterday at \(time)"
        }
        let month = months[((c.month ?? 1) - 1) % 12]
        let sameYear = c.year == calendar.component(.year, from: now)
        let year = sameYear ? "" : " \(c.year ?? 0)"
        return "on \(c.day ?? 1) \(month)\(year) at \(time)"
    }
}
