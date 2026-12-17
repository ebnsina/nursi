import Foundation
import os

let log = Logger(subsystem: "com.ebnsina.nursi", category: "app")

struct Settings: Codable, Equatable {
    var options = SessionOptions()
    var limits = Limits()
    var rules: [Rule] = []
    var toggleKey: KeyCombo?
    var displayKey: KeyCombo?
}

/// Settings and history, saved on this Mac only.
enum Storage {
    private static let settingsKey = "settings", historyKey = "history"

    static func loadSettings() throws -> Settings { try load(settingsKey) ?? Settings() }
    static func loadHistory() throws -> [HistoryEntry] { try load(historyKey) ?? [] }
    static func save(_ settings: Settings) { save(settings, settingsKey) }
    static func save(_ history: [HistoryEntry]) { save(history, historyKey) }

    private static func load<T: Decodable>(_ key: String) throws -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            // Keep the unreadable copy: the next save would overwrite it.
            UserDefaults.standard.set(data, forKey: "\(key).unreadable")
            log.error("Can't read saved \(key): \(error)")
            throw error
        }
    }

    private static func save(_ value: some Encodable, _ key: String) {
        do {
            UserDefaults.standard.set(try JSONEncoder().encode(value), forKey: key)
        } catch {
            log.fault("Can't save \(key): \(error)")
        }
    }
}
