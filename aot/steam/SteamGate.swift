// SPDX-License-Identifier: GPL-3.0-or-later
// Steam sign-in for the no-JIT app: Madeira's own sign-in sheet (SwiftSteam, Copyright 2026
// Jfishin, 125hz) and the one-use sign-in file that the Steam host reads (format from
// MadeiraDock.swift). The token stays in the Keychain; nothing here logs it.
import SwiftUI
import UIKit


@objc(SteamGate) final class SteamGate: NSObject {
    @objc static var signedIn: Bool { SteamSignIn.isSignedIn }

    /// Shows the sign-in sheet; `done` runs when it closes, signed in or not.
    @objc @MainActor static func present(from host: UIViewController, done: @escaping () -> Void) {
        let sheet = UIHostingController(rootView: SteamSignInView().onDisappear(perform: done))
        LogStore.shared.log("steam-gate: presenting sheet; host in window=\(host.view.window != nil), already presenting=\(host.presentedViewController != nil)")
        host.present(sheet, animated: true) {
            LogStore.shared.log("steam-gate: sheet presented; in window=\(sheet.view.window != nil)")
        }
    }

    private static var folder: URL { FileManager.default.temporaryDirectory.appendingPathComponent("steam-transfer") }
    @objc static func clearTransfer() { try? FileManager.default.removeItem(at: folder) }

    /// Writes the sign-in for one launch and returns its Windows path, or nil when not signed in.
    @objc static func transfer(appID: UInt32) -> String? {
        clearTransfer()
        guard let c = SteamSignIn.credentialsForDock(), let id = subject(c.refreshToken) else { return nil }
        let name = Array(c.accountName.utf8), token = Array(c.refreshToken.utf8)
        guard (1...64).contains(name.count), (1...8192).contains(token.count) else { return nil }
        var d = Data("MDOCK001".utf8)
        func put(_ v: UInt64, _ n: Int) { for i in 0..<n { d.append(UInt8(truncatingIfNeeded: v >> (8 * i))) } }
        put(id, 8); put(UInt64(appID), 4); put(UInt64(name.count), 2); put(UInt64(token.count), 2)
        d.append(contentsOf: name); d.append(contentsOf: token)
        let file = folder.appendingPathComponent(UUID().uuidString)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try d.write(to: file, options: [.atomic, .completeFileProtection])
        } catch { return nil }
        return "\\\\?\\unix" + file.path.replacingOccurrences(of: "/", with: "\\")
    }

    private static func subject(_ token: String) -> UInt64? {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var s = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        s += String(repeating: "=", count: (4 - s.count % 4) % 4)
        guard let d = Data(base64Encoded: s), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let sub = j["sub"] as? String else { return nil }
        return UInt64(sub)
    }
}
