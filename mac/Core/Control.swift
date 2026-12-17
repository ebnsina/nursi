import Foundation

/// Messages between the `nursi` command and the app, over a local Mach port.
enum Control {
    static let portName = "com.ebnsina.nursi.control" as CFString

    enum Request: Codable, Equatable {
        case start(SessionEnd, displayOn: Bool?, lidClosed: Bool?)
        case stop
        case status
    }

    struct Reply: Codable, Equatable {
        var ok: Bool
        var message: String
    }

    /// Nil when the app isn't running.
    static func send(_ request: Request) throws -> Reply? {
        guard let port = CFMessagePortCreateRemote(nil, portName) else { return nil }
        var response: Unmanaged<CFData>?
        let status = CFMessagePortSendRequest(
            port, 0, try JSONEncoder().encode(request) as CFData, 5, 5, CFRunLoopMode.defaultMode.rawValue, &response)
        guard status == kCFMessagePortSuccess, let data = response?.takeRetainedValue() as Data? else {
            throw StartError("Nursi didn't answer. Quit it and try again.")
        }
        return try JSONDecoder().decode(Reply.self, from: data)
    }
}
