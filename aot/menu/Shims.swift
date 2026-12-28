// The few names Madeira's Steam files expect from the rest of its app, for this small one.
import Foundation

enum MadeiraConfig {
    static func get(_ key: String) -> String? { nil }
    static func flag(_ name: String, fallback: Bool = true) -> Bool {
        ProcessInfo.processInfo.environment[name].map { $0.trimmingCharacters(in: .whitespaces) != "0" } ?? fallback
    }
    @discardableResult static func set(_ key: String, _ value: String?) -> Bool { false }
}
final class LogStore {
    enum Level { case info, warning, error, debug, success }
    static let shared = LogStore()
    func log(_ line: String, level: Level = .info) { FileHandle.standardError.write(Data((line + "\n").utf8)) }
}
/// No external drives here.
enum ExternalDrives { static let statValidate = true }
enum MadeiraDock { static let prefix = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("prefix", isDirectory: true) }
/// Downloads from other computers at home are not used here: such messages are not read.
enum SteamLANPeer {
    struct Packet { var clientID: UInt64 = 0, payload = Data() }
    struct Status { var hostname = "", clientID: UInt64 = 0, addresses: [String] = [] }
    static func relayedPacket(_ d: Data) -> Packet? { nil }
    static func parseStatus(_ d: Data) -> Status? { nil }
    static func packetType(_ b: [UInt8]) -> Int { -1 }
    static func steamBroadcast(steamID: UInt64, clientID: UInt64, payload: Data) -> Data { Data() }
}
final class SteamLANRelay { static let shared = SteamLANRelay(); var ownStatus: (clientID: UInt64, status: Data)? { nil }; func record(_ s: SteamLANPeer.Status) -> Bool { false } }
