// Steam Cloud saves for the game (GameConfig: its Steam id, folders and test worlds come from games/<id>/). Madeira's SteamCloud.swift compares, plans and transfers; this runs it for one game and keeps its state.
// Copies only what changed on one side since the last sync. What changed on both is the player's choice, and whatever a sync replaces is
// kept in Documents/Save Backups first.
import CryptoKit
import SwiftUI

@MainActor final class CloudSaves: ObservableObject {
    static let shared = CloudSaves()
    static let app = GameConfig.steamAppID
    /// The speed tests' own world never leaves the phone.
    private static let testWorlds = GameConfig.testWorlds

    enum Phase: Equatable { case idle, checking, copying(String, Int, Int), failed(String) }
    @Published private(set) var phase = Phase.idle
    @Published private(set) var plan: SteamCloudPlan?
    @Published private(set) var saves = 0                       // files the cloud holds
    @Published private(set) var lastSync = UserDefaults.standard.object(forKey: "cloudLastSync") as? Date { didSet { UserDefaults.standard.set(lastSync, forKey: "cloudLastSync") } }
    @Published var on = UserDefaults.standard.object(forKey: "cloudOn") as? Bool ?? true { didSet { UserDefaults.standard.set(on, forKey: "cloudOn"); if !on { plan = nil; phase = .idle } } }
    var busy: Bool { switch phase { case .checking, .copying: true; default: false } }
    var copying: Bool { if case .copying = phase { true } else { false } }
    var conflicts: Int { plan?.conflicts.count ?? 0 }
    /// Before the first sync here nothing is copied without being asked for.
    var firstTime: Bool { record.isEmpty }

    #if MENU_TRY
    func pretend(_ what: String) {
        let e = SteamCloudEntry(path: "a", kind: .differ, cloudTime: 1798300000, localTime: 1798400000); saves = 14; plan = SteamCloudPlan(download: what == "first" ? [e, e, e] : [], conflicts: what == "choose" ? [e, e] : [])
        if what == "done" { lastSync = Date().addingTimeInterval(-90) }; if what == "copy" { phase = .copying("Getting saves", 3, 14) }; if what == "fail" { phase = .failed("Steam could not be reached.") }
    }
    #endif

    private let session = SteamSession()
    private lazy var fetcher = SteamLibraryFetcher(session: session)
    private var info: SteamAppInfo?
    private var account: String? { SteamSignIn.accountName.map { SteamCloudPlan.hex(Data(SHA256.hash(data: Data($0.lowercased().utf8)))) } }

    // The checksum of every save when both sides last had the same, for the signed-in account only.
    private struct Record: Codable { var account: String; var files: [String: String] }
    private static var folder: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(GameConfig.cloudStateFolder, isDirectory: true) }
    private var recordFile: URL { Self.folder.appendingPathComponent("cloud-record.json") }
    private var record: [String: String] {
        guard let account, let d = try? Data(contentsOf: recordFile), let r = try? JSONDecoder().decode(Record.self, from: d), r.account == account else { return [:] }
        return r.files
    }
    private func remember(_ new: [String: String]) throws {
        guard !new.isEmpty, let account else { return }
        var r = record; r.merge(new) { $1 }
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(Record(account: account, files: r)).write(to: recordFile, options: .atomic)
    }

    private func paths() async throws -> (SteamAppInfo, SteamCloudPaths) {
        try await session.ensureConnected()
        if info == nil { info = try await fetcher.fetchAppInfo(appID: UInt32(Self.app)) }
        guard let info else { throw SteamFileError.invalid("Steam did not describe the game's saves.") }
        let drive = Game.drive, steam = drive.appendingPathComponent("Program Files (x86)/Steam", isDirectory: true)
        return (info, SteamCloudPaths(drive: drive, userFolder: drive.appendingPathComponent("users/mobile", isDirectory: true), installFolder: steam.appendingPathComponent("steamapps/common/" + GameConfig.installFolder, isDirectory: true),
            remoteFolder: steam.appendingPathComponent("userdata/\(session.steamID & 0xFFFF_FFFF)/\(Self.app)/remote", isDirectory: true), steamID: session.steamID, overrides: info.rootOverrides))
    }

    /// Compares both sides. Copies nothing.
    @discardableResult func check() async -> Bool {
        guard on, !busy, SteamSignIn.isSignedIn else { return false }
        phase = .checking; let ok = await compare(); if ok { phase = .idle }; return ok
    }
    private func compare() async -> Bool {
        do {
            let (info, paths) = try await paths()
            var ask = ProtobufEncoder(); ask.writeUInt32(fieldNumber: 1, value: UInt32(Self.app)); ask.writeUInt64(fieldNumber: 2, value: 0)
            let answer = try await session.callServiceMethodWithResult(method: .cloudGetAppFileChangelist, body: ask.data, timeout: 20)
            guard answer.eresult == 1 || answer.eresult == 0 else { throw SteamError.requestRefused(answer.eresult) }
            let list = try SteamCloudListing.parse(answer.body), files = info.saveFiles
            var audit = try await Task.detached(priority: .utility) { try SteamCloudAudit.run(listing: list, saveFiles: files, paths: paths) }.value
            audit.entries.removeAll { e in Self.testWorlds.contains { e.path.uppercased().contains($0) } }
            let p = SteamCloudPlan.make(audit: audit, baseline: record)
            saves = audit.cloudFiles; plan = p
            // Before the first sync has been asked for, nothing is noted down either: "firstTime" stays true.
            if !firstTime || p.download.isEmpty && p.upload.isEmpty && p.conflicts.isEmpty { try remember(p.settled); if p.download.isEmpty, p.upload.isEmpty, p.conflicts.isEmpty { lastSync = Date() } }
            SteamLog.event("[cloud] in the cloud=\(audit.cloudFiles) same=\(audit.count(.same)) down=\(p.download.count) up=\(p.upload.count) choose=\(p.conflicts.count) elsewhere=\(audit.unmapped.count) rules=\(files.count)")
            return true
        } catch { fail(error); return false }
    }
    private func fail(_ error: Error) { phase = .failed(SteamSignIn.message(error)); SteamLog.event("[cloud] stopped reason=\(SteamSignIn.reason(error))") }

    /// Compares, then copies what changed on one side only.
    func sync() async {
        guard on, !busy, SteamSignIn.isSignedIn else { return }
        phase = .checking
        guard await compare(), let p = plan else { return }
        do {
            try remember(p.settled); try await download(p.download); try await upload(p.upload)
            if p.download.isEmpty && p.upload.isEmpty { if p.conflicts.isEmpty { lastSync = Date() } } else if await !compare() { return }
            phase = .idle
        } catch { fail(error) }
    }
    /// For saves that changed on both sides: which one to keep. The other is backed up.
    func settle(keepCloud: Bool) async {
        guard let p = plan, !p.conflicts.isEmpty, !busy else { return }
        do {
            if keepCloud { try await download(p.conflicts.filter { $0.kind != .localOnly }) } else {
                try remember(Dictionary(p.conflicts.filter { $0.kind == .cloudOnly }.map { ($0.key, SteamCloudPlan.deletedMark + SteamCloudPlan.hex($0.cloudSHA)) }) { a, _ in a })
                try await upload(p.conflicts.filter { $0.kind != .cloudOnly })
            }
            phase = .idle
        } catch { fail(error); return }
        await sync()
    }

    private lazy var backup: URL = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Save Backups/" + f.string(from: Date()), isDirectory: true) }()
    private func fetch(_ e: SteamCloudEntry) async throws -> Data {
        var r = ProtobufEncoder(); r.writeUInt32(fieldNumber: 1, value: UInt32(Self.app)); r.writeString(fieldNumber: 2, value: e.path)
        return try await SteamCloudTransfer.fetch(SteamCloudDownloadInfo.parse(session.callServiceMethod(method: .cloudClientFileDownload, body: r.data, timeout: 20)), expectedSHA: e.cloudSHA)
    }
    private func download(_ list: [SteamCloudEntry]) async throws {
        guard !list.isEmpty else { return }
        let (_, paths) = try await paths()
        // All of them first: a world is several files that belong together.
        var got: [(SteamCloudEntry, URL, [String], Data)] = []
        for e in list {
            phase = .copying("Getting saves", got.count + 1, list.count)
            guard let at = paths.location(cloudPath: e.path) else { continue }
            got.append((e, try paths.resolve(base: at.base, parts: at.parts), at.parts, try await fetch(e)))
        }
        for (e, url, parts, data) in got { try SteamCloudTransfer.place(data, at: url, backupTo: backup.appendingPathComponent("phone"), relative: parts, time: e.cloudTime); try remember([e.key: SteamCloudPlan.hex(e.cloudSHA)]) }
    }
    private func upload(_ list: [SteamCloudEntry]) async throws {
        guard !list.isEmpty else { return }
        let (info, paths) = try await paths(); var files: [(SteamCloudEntry, Data)] = []
        for e in list {
            guard let at = paths.location(cloudPath: e.path) else { continue }
            files.append((e, try Data(contentsOf: paths.resolve(base: at.base, parts: at.parts))))
            guard !e.cloudSHA.isEmpty else { continue }      // Steam keeps no copy of what an upload replaces
            var to = backup.appendingPathComponent("cloud", isDirectory: true); for p in at.parts { to.appendPathComponent(p) }
            let old = try await fetch(e); try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true); try old.write(to: to, options: .atomic)
        }
        guard !files.isEmpty else { return }
        let id = UserDefaults.standard.string(forKey: "cloudClient").flatMap(UInt64.init) ?? { let v = UInt64.random(in: 1...UInt64(Int64.max)); UserDefaults.standard.set(String(v), forKey: "cloudClient"); return v }()
        var b = ProtobufEncoder(); b.writeUInt32(fieldNumber: 1, value: UInt32(Self.app)); b.writeString(fieldNumber: 2, value: "iPhone")
        for (e, _) in files { b.writeString(fieldNumber: 3, value: e.path) }
        b.writeUInt64(fieldNumber: 5, value: id); b.writeUInt64(fieldNumber: 6, value: UInt64(info.buildID))
        let batch = try Self.first(try await session.callServiceMethod(method: .cloudBeginAppUploadBatch, body: b.data, timeout: 30))
        guard batch != 0 else { throw SteamFileError.invalid("Steam did not open an upload.") }
        func close(_ ok: Bool) async { var r = ProtobufEncoder(); r.writeUInt32(fieldNumber: 1, value: UInt32(Self.app)); r.writeUInt64(fieldNumber: 2, value: batch); r.writeUInt32(fieldNumber: 3, value: ok ? 1 : 2)
            _ = try? await session.callServiceMethod(method: .cloudCompleteAppUploadBatch, body: r.data, timeout: 30) }
        do {
            for (n, (e, data)) in files.enumerated() {
                phase = .copying("Sending saves", n + 1, files.count); let sha = Data(Insecure.SHA1.hash(data: data)); var r = ProtobufEncoder()
                r.writeUInt32(fieldNumber: 1, value: UInt32(Self.app)); r.writeUInt32(fieldNumber: 2, value: UInt32(data.count)); r.writeUInt32(fieldNumber: 3, value: UInt32(data.count)); r.writeBytes(fieldNumber: 4, value: sha)
                r.writeUInt64(fieldNumber: 5, value: e.localTime); r.writeString(fieldNumber: 6, value: e.path); r.writeUInt32(fieldNumber: 7, value: 0xFFFF_FFFF); r.writeUInt32(fieldNumber: 9, value: session.cellID); r.writeUInt64(fieldNumber: 13, value: batch)
                let reply = try await session.callServiceMethodWithResult(method: .cloudClientBeginFileUpload, body: r.data, timeout: 30), a = try SteamCloudUploadBlock.parse(reply.body)
                if SteamCloudUploadBlock.alreadyStored(result: reply.eresult, blocks: a.blocks.count) { continue }
                guard !a.encrypt else { throw SteamFileError.invalid("Steam asked for an encrypted upload, which is not supported.") }
                var sent: Error?; do { _ = try await SteamCloudTransfer.send(data, blocks: a.blocks) } catch { sent = error }
                var c = ProtobufEncoder(); c.writeBool(fieldNumber: 1, value: sent == nil); c.writeUInt32(fieldNumber: 2, value: UInt32(Self.app)); c.writeBytes(fieldNumber: 3, value: sha); c.writeString(fieldNumber: 4, value: e.path)
                let done = try Self.first(try await session.callServiceMethod(method: .cloudClientCommitFileUpload, body: c.data, timeout: 30))
                if let sent { throw sent }; guard done != 0 else { throw SteamFileError.invalid("Steam did not accept a save.") }
            }
            await close(true)
        } catch { await close(false); throw error }
    }
    private static func first(_ body: Data) throws -> UInt64 { var d = ProtobufDecoder(body); while let t = try d.readTag() { if t.fieldNumber == 1, t.wireType == .varint { return try d.readVarint() }; try d.skip(wireType: t.wireType) }; return 0 }

    /// The game signs in to Steam itself, and Steam allows one of the two at a time.
    func rest() async { await session.suspend() }
    func wake() { session.resume() }
    func signedOut() { plan = nil; info = nil; phase = .idle; lastSync = nil; Task { await session.disconnectGracefully() } }
}
