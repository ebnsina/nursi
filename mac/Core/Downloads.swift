import Foundation

enum Downloads {
    private static let partialExtensions: Set<String> = ["download", "crdownload", "part", "partial", "opdownload"]
    /// A paused or abandoned download stops growing. After this long it no longer counts.
    private static let staleAfter: TimeInterval = 120

    static func inProgress(in folder: URL, now: Date) throws -> Bool {
        try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
            .filter { partialExtensions.contains($0.pathExtension.lowercased()) }
            .contains { now.timeIntervalSince(lastWrite(to: $0)) < staleAfter }
    }

    /// Safari's `.download` is a folder, so the growing file is inside it.
    private static func lastWrite(to item: URL) -> Date {
        let inside = (try? FileManager.default.contentsOfDirectory(at: item, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        // A file that vanished mid-scan has just finished, so it counts as old.
        return (inside + [item])
            .compactMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
            .max() ?? .distantPast
    }
}
