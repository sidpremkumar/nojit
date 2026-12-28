// The menu's choices, and how they reach the game: some live in its settings files, some are set while it runs.
// Game-specific: this list is Palworld's (an Unreal Engine game: its switches, its two settings files, its own section in them).
// The folder and the picture size come from games/<id>/game.env; the choices themselves need rewriting for another game.
import SwiftUI

@MainActor final class GameSettings: ObservableObject {
    static let shared = GameSettings()
    private static let store = UserDefaults.standard
    private static func whole(_ k: String, _ d: Int) -> Int { store.object(forKey: k) as? Int ?? d }
    private static func yes(_ k: String, _ d: Bool) -> Bool { store.object(forKey: k) as? Bool ?? d }

    /// How sharply the 3D world is drawn, in % of the picture. 60 is what all speed tests use.
    @Published var sharpness = whole("sharpness", 60) { didSet { Self.store.set(sharpness, forKey: "sharpness") } }
    @Published var shadows = whole("shadows", 0) { didSet { Self.store.set(shadows, forKey: "shadows") } }
    @Published var plants = whole("plants", 0) { didSet { Self.store.set(plants, forKey: "plants") } }
    @Published var distance = whole("distance", 0) { didSet { Self.store.set(distance, forKey: "distance") } }
    @Published var effects = whole("effects", 0) { didSet { Self.store.set(effects, forKey: "effects") } }
    @Published var smooth = yes("smooth", true) { didSet { Self.store.set(smooth, forKey: "smooth") } }
    @Published var glow = yes("glow", true) { didSet { Self.store.set(glow, forKey: "glow") } }
    @Published var blur = yes("blur", false) { didSet { Self.store.set(blur, forKey: "blur") } }
    // How often Pals' animation is worked out: 0 leaves it to the game, 3 and 4 mean every 3rd and 4th frame (the game's own pal.CustomURO switches). Both also stop cloth and bouncy-part physics.
    @Published var palRate = whole("palRate", 0) { didSet { Self.store.set(palRate, forKey: "palRate") } }
    @Published var touch = yes("touch", true) { didSet { Self.store.set(touch, forKey: "touch") } }
    /// How strongly the touch controls show, in %.
    @Published var opacity = whole("opacity", 70) { didSet { Self.store.set(opacity, forKey: "opacity") } }
    enum Overlay: Int, CaseIterable { case off, fps, full; var name: String { ["Off", "FPS", "Full"][rawValue] } }
    @Published var overlay = Overlay(rawValue: whole("overlay", 0)) ?? .off { didSet { Self.store.set(overlay.rawValue, forKey: "overlay") } }

    enum Preset: String, CaseIterable, Identifiable { case fast = "Low", balanced = "Medium", pretty = "High"; var id: String { rawValue }
        var values: (Int, Int, Int, Int, Int) { switch self { case .fast: (60, 0, 0, 0, 0); case .balanced: (70, 1, 1, 1, 0); case .pretty: (85, 2, 2, 2, 1) } } }
    var preset: Preset? {
        get { Preset.allCases.first { $0.values == (sharpness, shadows, plants, distance, effects) } }
        set { if let v = newValue?.values { (sharpness, shadows, plants, distance, effects) = v } }
    }

    /// Before the game starts: environment for the graphics half, and the game's own files.
    func apply(prefix: URL) throws {
        // The same list as the tests' default in gfx_app.mm, with the choices put in.
        setenv("MADEIRA_CVARS", (["r.ScreenPercentage=\(sharpness)", "r.TemporalAA.Upsampling=1", "r.MotionBlurQuality=\(blur ? 2 : 0)", "r.AmbientOcclusionLevels=0", "r.SSR.Quality=0",
            "r.LightShaftQuality=0", "r.DepthOfFieldQuality=0", "r.BloomQuality=\(glow ? 1 : 0)", "foliage.LODDistanceScale=\([0.5, 0.75, 1.0][min(plants, 2)])", "r.DistanceFieldAO=0", "r.HeightFieldShadowing=0"]
            + (palRate > 0 ? ["pal.CustomURO.UpdateRate=\(palRate)", "pal.CustomURO.EvaluationRate=\(palRate)", "p.ClothPhysics=0", "p.RigidBodyNode=0"] : [])).joined(separator: ","), 1)
        setenv("MADEIRA_FRAMEGEN", smooth ? "1" : "0", 1)
        let folder = prefix.appendingPathComponent("drive_c/users/mobile/" + GameConfig.configFolder, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let groups = [("ResolutionQuality", sharpness), ("ViewDistanceQuality", distance), ("ShadowQuality", shadows), ("FoliageQuality", plants), ("EffectsQuality", effects)]
        let user = folder.appendingPathComponent("GameUserSettings.ini"), engine = folder.appendingPathComponent("Engine.ini")
        var a = try Ini(user), b = try Ini(engine)
        // First start: without these the game tests the "PC" and picks settings that do not fit in a phone's memory.
        for (k, v) in [("bUseVSync", "False"), ("ResolutionSizeX", "\(GameConfig.screenW)"), ("ResolutionSizeY", "\(GameConfig.screenH)"), ("LastUserConfirmedResolutionSizeX", "\(GameConfig.screenW)"), ("LastUserConfirmedResolutionSizeY", "\(GameConfig.screenH)"), ("FullscreenMode", "1"), ("Version", "5")] { a.set(k, v, in: "/Script/Engine.GameUserSettings", onlyIfMissing: true) }
        for (k, v) in [("GraphicsLevel", "Low"), ("bRunedBenchMark", "True"), ("bHasAppliedUserSetting", "True"), ("AntiAliasingType", "AAM_TemporalAA")] { a.set(k, v, in: "/Script/Pal.PalGameLocalSettings", onlyIfMissing: true) }
        for k in ["AntiAliasingQuality", "GlobalIlluminationQuality", "ReflectionQuality", "PostProcessQuality", "TextureQuality", "ShadingQuality"] { a.set("sg." + k, "0", in: "ScalabilityGroups", onlyIfMissing: true) }
        for (k, v) in groups { a.set("sg." + k, "\(v)", in: "ScalabilityGroups") }
        for (k, v) in [("r.LandscapeLOD0DistributionScale", "0.3"), ("r.LandscapeLODDistributionScale", "0.3"), ("r.TranslucentLightingVolume", "0"), ("r.Streaming.PoolSize", "600"), ("r.Streaming.LimitPoolSizeToVRAM", "1"), ("r.Streaming.MipBias", "2")] { b.set(k, v, in: "SystemSettings", onlyIfMissing: true) }
        try a.write(user); try b.write(engine)
    }
}

/// A Windows settings file, changed line by line; everything else in it stays as it is.
struct Ini {
    private var lines: [String], end: String, encoding = String.Encoding.utf8
    init(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { lines = []; end = "\r\n"; return }
        var used = String.Encoding.utf8; let text = try String(contentsOf: url, usedEncoding: &used); encoding = used
        end = text.contains("\r\n") ? "\r\n" : "\n"; lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
    }
    init(text: String) { end = "\n"; lines = text.components(separatedBy: "\n") }
    var text: String { lines.joined(separator: end) }
    mutating func set(_ key: String, _ value: String, in section: String, onlyIfMissing: Bool = false) {
        guard let s = lines.firstIndex(of: "[\(section)]") else { if lines.last?.isEmpty == false { lines.append("") }; lines += ["[\(section)]", "\(key)=\(value)", ""]; return }
        let e = lines[(s + 1)...].firstIndex { $0.hasPrefix("[") } ?? lines.count
        if let i = lines[(s + 1)..<e].firstIndex(where: { $0.hasPrefix(key + "=") }) { if !onlyIfMissing { lines[i] = "\(key)=\(value)" } } else { lines.insert("\(key)=\(value)", at: s + 1) }
    }
    func write(_ url: URL) throws { try text.data(using: encoding)?.write(to: url, options: .atomic) }
}
