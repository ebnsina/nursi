import Foundation

enum SessionEnd: Codable, Equatable {
    case never
    case at(Date)
    case app(bundleID: String, name: String)
    case process(pid: Int32, name: String)
    case downloads

    var label: String {
        switch self {
        case .never: "No time limit"
        case .at(let date): "Until \(date.formatted(date: .omitted, time: .shortened))"
        case .app(_, let name): "While \(name) is open"
        case .process(_, let name): "While \(name) runs"
        case .downloads: "While downloads finish"
        }
    }

    var isProcess: Bool {
        if case .process = self { true } else { false }
    }
}

struct SessionOptions: Codable, Equatable {
    var displayOn = true
    var lidClosed = false

    func merged(with other: SessionOptions) -> SessionOptions {
        SessionOptions(displayOn: displayOn || other.displayOn, lidClosed: lidClosed || other.lidClosed)
    }
}

struct Session: Identifiable, Equatable {
    let id = UUID()
    var end: SessionEnd
    var options: SessionOptions
    let started: Date
}

enum EndReason: String, Codable {
    case finished, stopped, replaced, battery, heat, quit

    var label: String {
        switch self {
        case .finished: "Finished"
        case .stopped: "Stopped by you"
        case .replaced: "Replaced by a new session"
        case .battery: "Battery was low"
        case .heat: "Mac was too hot with the lid closed"
        case .quit: "Nursi quit"
        }
    }
}

struct HistoryEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    let label: String
    let started: Date
    let ended: Date
    let reason: EndReason
}
