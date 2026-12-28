// The app's own start screen: sign in to Steam, sync saves, choose settings, play.
import SwiftUI
import UIKit

enum Game {
    static let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    static let drive = docs.appendingPathComponent("prefix/drive_c", isDirectory: true)
    static var there: Bool { demo || FileManager.default.fileExists(atPath: drive.appendingPathComponent(GameConfig.exePath).path) }
}

/// What gfx_app.mm uses. (The class keeps its first name, PalMenu, for every game: gfx_app.mm and the tests call it by that.)
@objc(PalMenu) @MainActor final class PalMenu: NSObject {
    private static var shown: UIViewController?
    private static weak var host: UIViewController?
    static let state = MenuState()
    /// Shows the menu over `host`; `play` runs once, when the player starts the game and the settings are in place.
    @objc static func show(on host: UIViewController, play: @escaping () -> Void) {
        state.play = play; self.host = host; put(on: host)
    }
    private static func put(on host: UIViewController) {
        let c = UIHostingController(rootView: MenuView(state: state)); c.view.backgroundColor = .black
        host.addChild(c); c.view.frame = host.view.bounds; c.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]; host.view.addSubview(c.view); c.didMove(toParent: host); shown = c
    }
    /// The game shows its first picture: out of the way.
    @objc static func gameVisible() {
        guard let c = shown else { return }; shown = nil
        UIView.animate(withDuration: 0.5, animations: { c.view.alpha = 0 }) { _ in c.willMove(toParent: nil); c.view.removeFromSuperview(); c.removeFromParent() }
    }
    @objc static func failed(_ why: String) { state.problem = why; state.starting = true; if shown == nil, let host { put(on: host) } }
    /// The game has closed: send the new saves now, while the app is still open.
    @objc static func ended() { failed("\(GameConfig.name) closed."); let c = CloudSaves.shared; c.wake(); if !c.firstTime { Task { await c.sync() } } }
    /// For tests with nobody at the phone: holds controller buttons as a finger would.
    @objc static func hold(_ buttons: UInt16) { PadHub.shared.touch.buttons = buttons }
    /// Where the game's 16:9 picture goes: as large as fits; at the top when the phone is held upright, so the controls are under it.
    @objc static func picture(in b: CGRect, safe: UIEdgeInsets) -> CGRect {
        let w = min(b.width, b.height * 16 / 9), h = w * 9 / 16
        return b.width > b.height * 1.15 ? CGRect(x: (b.width - w) / 2, y: (b.height - h) / 2, width: w, height: h) : CGRect(x: 0, y: safe.top, width: w, height: h)
    }
    /// What lies over the game: controls, performance overlay.
    @objc static func overlay() -> UIView { GameOverlay() }
}

/// aot/menu/try.sh shows the screens a signed-in player gets, without an account.
#if MENU_TRY
let demo = ProcessInfo.processInfo.environment["DEMO"] != nil
#else
let demo = false
#endif

@MainActor final class MenuState: ObservableObject {
    enum Page { case home, settings, saves }
    @Published var page = Page.home
    @Published var starting = false
    @Published var problem: String?
    var play: (() -> Void)?
    func start() async {
        guard !starting else { return }; starting = true
        await CloudSaves.shared.rest()
        do { try GameSettings.shared.apply(prefix: Game.docs.appendingPathComponent("prefix")) } catch { problem = "Your settings could not be saved: \(error.localizedDescription)"; starting = false; CloudSaves.shared.wake(); return }
        play?(); play = nil
    }
}

private let ink = Color(0x0A2C36), sunny = Color(0xFFD06A)
private extension View {
    /// A dark glass panel that stays readable over the picture.
    func panel(_ r: CGFloat = 22) -> some View { background(ink.opacity(0.80), in: RoundedRectangle(cornerRadius: r, style: .continuous)).overlay(RoundedRectangle(cornerRadius: r, style: .continuous).strokeBorder(.white.opacity(0.14))) }
}
private struct Big: ButtonStyle {
    @Environment(\.isEnabled) var on
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(.title2, design: .rounded, weight: .heavy)).foregroundStyle(ink).frame(maxWidth: .infinity, minHeight: 62)
            .background(LinearGradient(colors: [Color(0xFFE9A8), Color(0xFFBE4D)], startPoint: .top, endPoint: .bottom), in: Capsule()).overlay(Capsule().strokeBorder(.white.opacity(0.6), lineWidth: 1.5))
            .shadow(color: .black.opacity(0.35), radius: 12, y: 6).opacity(on ? 1 : 0.55).scaleEffect(c.isPressed ? 0.97 : 1).animation(.spring(duration: 0.2), value: c.isPressed)
    }
}
private struct Small: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View { c.label.font(.system(.body, design: .rounded, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 16).frame(minHeight: 44).background(.white.opacity(c.isPressed ? 0.30 : 0.16), in: Capsule()) }
}

struct MenuView: View {
    @ObservedObject var state: MenuState
    @ObservedObject private var steam = SteamSignInModel.shared
    @ObservedObject private var cloud = CloudSaves.shared
    @State private var signIn = false
    @State private var choose = false
    @Environment(\.accessibilityReduceMotion) private var calm

    private var signedIn: Bool { steam.signedIn || demo }
    private var name: String { demo ? "player" : steam.accountName ?? "Steam" }

    var body: some View {
        GeometryReader { g in
            let wide = g.size.width > g.size.height * 1.05
            ZStack {
                Backdrop(still: calm)
                if state.starting { starting(g.size) }
                else if state.page != .home { page.frame(maxWidth: 560).padding(.horizontal, 16).padding(.vertical, 8).transition(.move(edge: .bottom).combined(with: .opacity)) }
                else if wide { HStack(spacing: 24) { Logo(width: g.size.width * 0.42).frame(maxWidth: .infinity); home.frame(maxWidth: 380) }.padding(.horizontal, 28) }
                else { VStack(spacing: 0) { Logo(width: min(g.size.width * 0.86, 520)).padding(.top, g.size.height * 0.07); Spacer(minLength: 12); home.frame(maxWidth: 440) }.padding(.horizontal, 20).padding(.bottom, 14) }
            }.frame(width: g.size.width, height: g.size.height)
        }
        .environment(\.colorScheme, .dark).tint(sunny)
        .animation(.spring(duration: 0.4), value: state.page).animation(.easeInOut(duration: 0.4), value: state.starting)
        .sheet(isPresented: $signIn) { SteamSignInView() }
        .confirmationDialog("Your saves changed on this phone and in Steam Cloud", isPresented: $choose, titleVisibility: .visible) {
            Button("Look at my saves") { state.page = .saves }
            Button("Play with this phone's saves") { Task { await state.start() } }
        } message: { Text("Nothing is lost: both stay as they are until you pick one.") }
        .task { if ProcessInfo.processInfo.environment["PAL_PLAY"] != nil { try? await Task.sleep(for: .seconds(8)); await state.start() } }      // tests
        .task(id: steam.accountName) { guard steam.signedIn, Game.there, !state.starting else { return }; if cloud.firstTime { await cloud.check() } else { await cloud.sync() } }
    }

    // Home: what is left to do, then Play.
    private var home: some View {
        VStack(spacing: 12) {
            if !signedIn || !Game.there { steps } else {
                Button { if cloud.conflicts > 0 { choose = true } else { Task { await state.start() } } } label: { Label("Play", systemImage: "play.fill") }.buttonStyle(Big()).disabled(cloud.copying)
                Button { state.page = .saves } label: { row(cloudIcon, "Steam Cloud", cloudLine, warn: cloud.conflicts > 0 || failed) }
            }
            HStack(spacing: 12) {
                Button { state.page = .settings } label: { Label("Settings", systemImage: "slider.horizontal.3").frame(maxWidth: .infinity) }.buttonStyle(Tile())
                if signedIn { Button { signIn = true } label: { Label(name, systemImage: "person.crop.circle.fill").lineLimit(1).frame(maxWidth: .infinity) }.buttonStyle(Tile()).accessibilityLabel("Steam account") }
            }
        }
    }
    private struct Tile: ButtonStyle { func makeBody(configuration c: Configuration) -> some View { c.label.font(.system(.callout, design: .rounded, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 14).frame(minHeight: 50).panel(25).opacity(c.isPressed ? 0.7 : 1) } }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 14) {
            step(1, "Sign in to Steam", signedIn ? name : nil, done: signedIn, now: !signedIn)
            step(2, GameConfig.name, Game.there ? nil : "Not on this phone", done: Game.there, now: signedIn)
            step(3, "Steam Cloud", nil, done: false, now: false)
            if !signedIn { Button { signIn = true } label: { Text("Sign in with Steam") }.buttonStyle(Big()).padding(.top, 2) }
        }.foregroundStyle(.white).padding(18).frame(maxWidth: .infinity, alignment: .leading).panel(26)
    }
    private func step(_ n: Int, _ title: String, _ line: String?, done: Bool, now: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack { Circle().fill(done ? Color(0x6FD08C) : now ? sunny : .white.opacity(0.18)); if done { Image(systemName: "checkmark").font(.footnote.weight(.black)).foregroundStyle(ink) } else { Text("\(n)").font(.system(.footnote, design: .rounded, weight: .black)).foregroundStyle(now ? ink : .white) } }.frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.system(.headline, design: .rounded)); if let line { Text(line).font(.subheadline).foregroundStyle(.white.opacity(0.75)) } }.frame(minHeight: 28)
        }.accessibilityElement(children: .combine).accessibilityValue(done ? "Done" : "To do")
    }
    private func row(_ icon: String, _ title: String, _ line: String, warn: Bool) -> some View {
        HStack(spacing: 12) {
            if cloud.busy { ProgressView().frame(width: 28) } else { Image(systemName: icon).font(.title3).foregroundStyle(warn ? sunny : Color(0x8FE3B0)).frame(width: 28) }
            VStack(alignment: .leading, spacing: 1) { Text(title).font(.system(.headline, design: .rounded)); Text(line).font(.subheadline).foregroundStyle(.white.opacity(0.78)).lineLimit(2).multilineTextAlignment(.leading) }
            Spacer(minLength: 0); Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.white.opacity(0.5))
        }.foregroundStyle(.white).padding(.horizontal, 16).frame(minHeight: 64).panel()
    }

    private var failed: Bool { if case .failed = cloud.phase { true } else { false } }
    private var cloudIcon: String { !cloud.on ? "icloud.slash.fill" : failed || cloud.conflicts > 0 ? "exclamationmark.icloud.fill" : cloud.lastSync == nil ? "icloud.fill" : "checkmark.icloud.fill" }
    private var cloudLine: String {
        guard cloud.on else { return "Off" }
        switch cloud.phase {
        case .checking: return "Checking your saves…"
        case .copying(let what, let n, let of): return "\(what) \(n) of \(of)…"
        case .failed(let why): return "Not synced. \(why)"
        case .idle: break
        }
        guard let p = cloud.plan else { return "Not checked yet" }
        if !p.conflicts.isEmpty { return "Pick which saves to keep" }
        if !p.download.isEmpty || !p.upload.isEmpty { return "Ready for the first sync" }
        return cloud.lastSync.map { "Synced \($0.formatted(.relative(presentation: .named)))" } ?? "Up to date"
    }

    // Settings and saves share one frame.
    private var page: some View {
        VStack(spacing: 0) {
            HStack { Text(state.page == .settings ? "Settings" : "Steam Cloud").font(.system(.title2, design: .rounded, weight: .heavy)).accessibilityAddTraits(.isHeader); Spacer()
                Button("Done") { state.page = .home }.buttonStyle(Small()) }.padding(.horizontal, 20).padding(.vertical, 14)
            ScrollView { Group { if state.page == .settings { SettingsPage() } else { SavesPage(line: cloudLine, icon: cloudIcon) } }.padding(.horizontal, 20).padding(.bottom, 24) }.scrollBounceBehavior(.basedOnSize)
        }.foregroundStyle(.white).background(ink.opacity(0.90), in: RoundedRectangle(cornerRadius: 28, style: .continuous)).clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private func starting(_ z: CGSize) -> some View {
        VStack(spacing: 18) {
            Logo(width: min(z.width * 0.76, 480)).padding(.bottom, 10)
            VStack(spacing: 12) {
            if let why = state.problem { Text(why).font(.system(.title3, design: .rounded, weight: .bold)).multilineTextAlignment(.center); Text("To play again, close this app and open it again.").font(.subheadline).foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.center)
                if cloud.on, !cloud.firstTime { Label(cloudLine, systemImage: cloudIcon).font(.subheadline) } }
            else { ProgressView().controlSize(.large); Text("Starting…").font(.headline) }
            }.padding(24).frame(minWidth: 260).panel(26)
        }.foregroundStyle(.white).padding(24)
    }
}

private struct SettingsPage: View {
    @ObservedObject private var s = GameSettings.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            head("Graphics")
            HStack(spacing: 10) { ForEach(GameSettings.Preset.allCases) { p in let on = s.preset == p
                Button { s.preset = p } label: { Text(p.rawValue).font(.system(.headline, design: .rounded)).foregroundStyle(on ? ink : .white).frame(maxWidth: .infinity, minHeight: 50).background(on ? AnyShapeStyle(sunny) : AnyShapeStyle(.white.opacity(0.12)), in: RoundedRectangle(cornerRadius: 14, style: .continuous)) }.accessibilityAddTraits(on ? .isSelected : []) } }
            pick("Resolution scale", $s.sharpness, [(50, "50%"), (60, "60%"), (70, "70%"), (85, "85%")])
            pick("Shadows", $s.shadows, levels); pick("Grass Details", $s.plants, levels); pick("View Distance", $s.distance, levels); pick("Effects Quality", $s.effects, levels)
            toggle("Frame Generation", $s.smooth); toggle("Bloom", $s.glow); toggle("Motion Blur", $s.blur)
            // Game-specific: this one choice is Palworld's own switch (pal.CustomURO, see GameSettings.swift).
            pick("Pal animation", $s.palRate, [(0, "Full"), (3, "Balanced"), (4, "Fast")])
            head("Screen")
            toggle("Touch controls", $s.touch)
            pick("Controls opacity", $s.opacity, [(40, "40%"), (70, "70%"), (100, "100%")])
            pick("Performance overlay", Binding(get: { s.overlay.rawValue }, set: { s.overlay = .init(rawValue: $0) ?? .off }), GameSettings.Overlay.allCases.map { ($0.rawValue, $0.name) })
        }
    }
    private let levels = [(0, "Low"), (1, "Medium"), (2, "High")]
    private func head(_ t: String) -> some View { Text(t).font(.system(.headline, design: .rounded, weight: .heavy)).foregroundStyle(sunny).accessibilityAddTraits(.isHeader) }
    private func pick(_ t: String, _ v: Binding<Int>, _ o: [(Int, String)]) -> some View { VStack(alignment: .leading, spacing: 6) { Text(t).font(.body.weight(.medium)); Picker(t, selection: v) { ForEach(o, id: \.0) { Text($0.1).tag($0.0) } }.pickerStyle(.segmented) } }
    private func toggle(_ t: String, _ v: Binding<Bool>) -> some View { Toggle(t, isOn: v).font(.body.weight(.medium)).tint(Color(0x5CC487)) }
}

private struct SavesPage: View {
    @ObservedObject private var cloud = CloudSaves.shared
    @State private var keep: Bool?
    var line: String, icon: String
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Toggle("Sync my saves", isOn: $cloud.on).font(.body.weight(.medium)).tint(Color(0x5CC487))
            if cloud.on {
                HStack(spacing: 14) { if cloud.busy { ProgressView() } else { Image(systemName: icon).font(.title) }; Text(line).font(.system(.headline, design: .rounded)) }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                if let p = cloud.plan {
                    VStack(spacing: 10) { count("In Steam Cloud", cloud.saves); count("To get from the cloud", p.download.count); count("To send from this phone", p.upload.count); if !p.conflicts.isEmpty { count("Changed on both", p.conflicts.count) } }
                    if !p.conflicts.isEmpty { conflict(p.conflicts) }
                }
                if cloud.conflicts == 0 { Button { Task { await cloud.sync() } } label: { Text(cloud.firstTime ? "Start syncing" : "Sync now") }.buttonStyle(Big()).disabled(cloud.busy) }
                Text("Syncs when you open the app. Replaced saves are kept in Save Backups.").font(.footnote).foregroundStyle(.white.opacity(0.7))
            }
        }
        .confirmationDialog(keep == true ? "Use the cloud's saves on this phone?" : "Send this phone's saves to the cloud?", isPresented: Binding(get: { keep != nil }, set: { if !$0 { keep = nil } }), titleVisibility: .visible) {
            if let k = keep { Button(k ? "Use the cloud's saves" : "Use this phone's saves", role: .destructive) { Task { await cloud.settle(keepCloud: k) } } }
        } message: { Text("The other version is kept in Save Backups.") }
    }
    private func count(_ t: String, _ n: Int) -> some View { HStack { Text(t); Spacer(); Text(n == 1 ? "1 file" : "\(n) files").monospacedDigit().foregroundStyle(.white.opacity(0.8)) } }
    private func conflict(_ c: [SteamCloudEntry]) -> some View {
        func when(_ t: UInt64?) -> String { guard let t, t > 0 else { return "no save" }; return Date(timeIntervalSince1970: Double(t)).formatted(date: .abbreviated, time: .shortened) }
        return VStack(alignment: .leading, spacing: 10) {
            Text("Which saves do you want to keep?").font(.system(.headline, design: .rounded))
            HStack(spacing: 10) { side("Steam Cloud", "Last played \(when(c.map(\.cloudTime).max()))") { keep = true }; side("This phone", "Last played \(when(c.map(\.localTime).max()))") { keep = false } }
        }
    }
    private func side(_ t: String, _ l: String, _ go: @escaping () -> Void) -> some View { Button(action: go) { VStack(alignment: .leading, spacing: 4) { Text(t).font(.system(.headline, design: .rounded)); Text(l).font(.footnote).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.leading) }.padding(14).frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading).background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous)) }.disabled(cloud.busy) }
}
