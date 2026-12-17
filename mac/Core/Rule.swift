import Foundation

struct Rule: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = ""
    var enabled = true
    var conditions: [Condition] = []
    var options = SessionOptions()

    var isComplete: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && !conditions.isEmpty && conditions.allSatisfy(\.isComplete)
    }

    func matches(_ world: World, now: Date, calendar: Calendar = .current) -> Bool {
        enabled && isComplete && conditions.allSatisfy { $0.matches(world, now: now, calendar: calendar) }
    }
}

struct Condition: Codable, Identifiable, Equatable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case appRunning, appInFront, process
        case externalDisplay, powerAdapter, battery
        case wifi, usb, bluetooth, volume, audioOutput
        case cpu, schedule

        var id: Self { self }
        var usesPercent: Bool { self == .battery || self == .cpu }
        var usesValue: Bool {
            switch self {
            case .externalDisplay, .powerAdapter, .battery, .cpu, .schedule: false
            default: true
            }
        }
    }

    var id = UUID()
    var kind: Kind
    /// What to look for: a bundle id for apps, otherwise the name as macOS reports it.
    var value = ""
    /// The name shown for `value` when the two differ (apps).
    var valueName = ""
    var percent = 50
    /// Calendar weekdays, 1 = Sunday.
    var days: Set<Int> = [2, 3, 4, 5, 6]
    /// Minutes after midnight. Equal times mean the whole day.
    var from = 9 * 60
    var to = 17 * 60

    var isComplete: Bool {
        if kind == .schedule { return !days.isEmpty }
        return !kind.usesValue || !value.trimmingCharacters(in: .whitespaces).isEmpty
    }

    func matches(_ world: World, now: Date, calendar: Calendar) -> Bool {
        switch kind {
        case .appRunning: world.runningApps.contains(value)
        case .appInFront: world.frontApp == value
        case .process: world.processes.contains(value)
        case .externalDisplay: world.externalDisplay
        case .powerAdapter: world.pluggedIn
        case .battery: world.battery.map { $0 > percent } ?? false
        case .wifi: world.wifi == value
        case .usb: world.usb.contains(value)
        case .bluetooth: world.bluetooth.contains(value)
        case .volume: world.volumes.contains(value)
        case .audioOutput: world.audioOutput == value
        case .cpu: world.cpu > Double(percent)
        case .schedule: scheduleMatches(now, calendar)
        }
    }

    private func scheduleMatches(_ now: Date, _ calendar: Calendar) -> Bool {
        let parts = calendar.dateComponents([.weekday, .hour, .minute], from: now)
        let today = parts.weekday!, minute = parts.hour! * 60 + parts.minute!
        if from == to { return days.contains(today) }
        if from < to { return days.contains(today) && minute >= from && minute < to }
        // Past midnight, the hours still belong to the day the schedule started on.
        let yesterday = today == 1 ? 7 : today - 1
        return (days.contains(today) && minute >= from) || (days.contains(yesterday) && minute < to)
    }
}

/// Everything rules and safety limits can look at, as last reported by macOS.
struct World: Equatable {
    var runningApps: Set<String> = []
    var frontApp: String?
    var processes: Set<String> = []
    var externalDisplay = false
    var pluggedIn = true
    /// Nil on Macs without a battery.
    var battery: Int?
    var wifi: String?
    var usb: Set<String> = []
    var bluetooth: Set<String> = []
    var volumes: Set<String> = []
    var audioOutput: String?
    /// Highest load over the last minute, so a short dip doesn't end a rule.
    var cpu = 0.0
    var lidClosed = false
    var tooHot = false
    var downloading = false
}
