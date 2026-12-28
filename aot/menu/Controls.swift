// Over the game: an Xbox controller drawn on the glass, real controllers over Bluetooth, and the performance overlay.
// All of it reaches the game the way a real Xbox controller would (Winios/WiniosGamepad.h, then Windows' XInput).
import GameController
import SwiftUI
import UIKit

/// struct winios_gamepad
struct PadState: Equatable { var packet: UInt32 = 0, buttons: UInt16 = 0, lt: UInt8 = 0, rt: UInt8 = 0, lx: Int16 = 0, ly: Int16 = 0, rx: Int16 = 0, ry: Int16 = 0, connected: UInt8 = 1, r0: UInt8 = 0, r1: UInt8 = 0, r2: UInt8 = 0 }
@_silgen_name("winios_gamepad_set_state") private func sendPad(_ index: Int32, _ state: UnsafeRawPointer?)
/// Pictures shown so far, and the longest wait between two since the last call, in ms (gfx_app.mm).
@_silgen_name("pal_pictures") func palPictures() -> UInt32
@_silgen_name("pal_longest_wait") func palLongestWait() -> Double
@_silgen_name("os_proc_available_memory") private func memoryLeft() -> Int

enum Xbox: UInt16 { case up = 0x0001, down = 0x0002, left = 0x0004, right = 0x0008, menu = 0x0010, view = 0x0020, l3 = 0x0040, r3 = 0x0080, lb = 0x0100, rb = 0x0200, a = 0x1000, b = 0x2000, x = 0x4000, y = 0x8000 }

@MainActor final class PadHub {
    static let shared = PadHub()
    var touch = PadState() { didSet { if real == nil, touchOn, touch != oldValue { push(touch) } } }
    var touchOn = false { didSet { refresh() } }
    private(set) var real: GCController?
    var changed: () -> Void = {}
    private var watching: [NSObjectProtocol] = []

    func start() {
        guard watching.isEmpty else { return }
        for n in [Notification.Name.GCControllerDidConnect, .GCControllerDidDisconnect, .GCControllerDidBecomeCurrent] {
            watching.append(NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { _ in MainActor.assumeIsolated { PadHub.shared.refresh() } })
        }
        refresh()
    }
    private func refresh() {
        #if MENU_TRY
        NSLog("PADS \(GCController.controllers().map { ($0.vendorName ?? "?", $0.extendedGamepad != nil) })"); if ProcessInfo.processInfo.environment["NOPAD"] != nil { if touchOn { push(touch) }; return }
        #endif
        let all = GCController.controllers().filter { $0.extendedGamepad != nil }, next = GCController.current.flatMap { c in all.first { $0 === c } } ?? all.first
        if next !== real {
            real?.extendedGamepad?.valueChangedHandler = nil; real = next; next?.playerIndex = .index1
            // The buttons iOS would otherwise keep for itself.
            next?.extendedGamepad.map { p in for b in [p.buttonMenu, p.buttonOptions].compactMap({ $0 }) { b.preferredSystemGestureState = .disabled } }
            next?.extendedGamepad?.valueChangedHandler = { p, _ in MainActor.assumeIsolated { PadHub.shared.push(Self.read(p)) } }
            changed()
        }
        if let p = real?.extendedGamepad { push(Self.read(p)) } else if touchOn { push(touch) } else { sendPad(0, nil) }
    }
    private func push(_ s: PadState) { withUnsafeBytes(of: s) { sendPad(0, $0.baseAddress) } }
    nonisolated static func axis(_ v: Float) -> Int16 { Int16((max(-1, min(1, v)) * 32767).rounded()) }
    private static func read(_ p: GCExtendedGamepad) -> PadState {
        var s = PadState()
        func on(_ b: GCControllerButtonInput?, _ x: Xbox) { if b?.isPressed == true { s.buttons |= x.rawValue } }
        on(p.buttonA, .a); on(p.buttonB, .b); on(p.buttonX, .x); on(p.buttonY, .y); on(p.leftShoulder, .lb); on(p.rightShoulder, .rb); on(p.buttonMenu, .menu); on(p.buttonOptions, .view)
        on(p.leftThumbstickButton, .l3); on(p.rightThumbstickButton, .r3); on(p.dpad.up, .up); on(p.dpad.down, .down); on(p.dpad.left, .left); on(p.dpad.right, .right)
        s.lt = UInt8((p.leftTrigger.value * 255).rounded()); s.rt = UInt8((p.rightTrigger.value * 255).rounded())
        s.lx = axis(p.leftThumbstick.xAxis.value); s.ly = axis(p.leftThumbstick.yAxis.value); s.rx = axis(p.rightThumbstick.xAxis.value); s.ry = axis(p.rightThumbstick.yAxis.value)
        return s
    }
}

private let glass = UIColor(white: 0, alpha: 0.42), edge = UIColor(white: 1, alpha: 0.45), lit = UIColor(white: 1, alpha: 0.40)

/// One round or pill-shaped button, held while touched.
private final class Key: UIView {
    let act: (Bool) -> Void; private let tap = UIImpactFeedbackGenerator(style: .light)
    init(_ text: String?, symbol: String? = nil, color: UIColor = .white, name: String, act: @escaping (Bool) -> Void) {
        self.act = act; super.init(frame: .zero); backgroundColor = glass; layer.borderColor = edge.cgColor; layer.borderWidth = 1.5; accessibilityLabel = name; isAccessibilityElement = true; accessibilityTraits = .button
        let l = UILabel(); l.textAlignment = .center; l.textColor = color; l.font = .systemFont(ofSize: 20, weight: .bold); l.adjustsFontSizeToFitWidth = true; l.text = text
        if let symbol { let i = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .bold))); i.tintColor = color; i.contentMode = .center; i.autoresizingMask = [.flexibleWidth, .flexibleHeight]; addSubview(i) }
        l.autoresizingMask = [.flexibleWidth, .flexibleHeight]; addSubview(l)
    }
    required init?(coder: NSCoder) { nil }
    override func layoutSubviews() { super.layoutSubviews(); layer.cornerRadius = min(bounds.width, bounds.height) / 2; subviews.forEach { $0.frame = bounds } }
    // A finger is wider than a small button.
    override func point(inside p: CGPoint, with e: UIEvent?) -> Bool { bounds.insetBy(dx: min(0, (bounds.width - 52) / 2) - 4, dy: min(0, (bounds.height - 52) / 2) - 4).contains(p) }
    private func set(_ on: Bool) { backgroundColor = on ? lit : glass; if on { tap.impactOccurred(intensity: 0.6) }; act(on) }
    override func touchesBegan(_ t: Set<UITouch>, with e: UIEvent?) { set(true) }
    override func touchesEnded(_ t: Set<UITouch>, with e: UIEvent?) { set(false) }
    override func touchesCancelled(_ t: Set<UITouch>, with e: UIEvent?) { set(false) }
}
/// A thumb stick; a quick double tap clicks it (L3, R3).
private final class Stick: UIView {
    let move: (Float, Float) -> Void, click: (Bool) -> Void; private let knob = UIView(); private var last = 0.0
    init(name: String, move: @escaping (Float, Float) -> Void, click: @escaping (Bool) -> Void) {
        self.move = move; self.click = click; super.init(frame: .zero); backgroundColor = UIColor(white: 0, alpha: 0.22); layer.borderColor = edge.cgColor; layer.borderWidth = 1.5
        knob.backgroundColor = UIColor(white: 1, alpha: 0.42); knob.isUserInteractionEnabled = false; addSubview(knob); accessibilityLabel = name; isAccessibilityElement = true
    }
    required init?(coder: NSCoder) { nil }
    override func layoutSubviews() { super.layoutSubviews(); layer.cornerRadius = bounds.width / 2; let k = bounds.width * 0.42; knob.bounds = CGRect(x: 0, y: 0, width: k, height: k); knob.layer.cornerRadius = k / 2; knob.center = CGPoint(x: bounds.midX, y: bounds.midY) }
    override func point(inside p: CGPoint, with e: UIEvent?) -> Bool { bounds.insetBy(dx: -14, dy: -14).contains(p) }
    private func at(_ t: Set<UITouch>) { guard let p = t.first?.location(in: self) else { return }
        let r = bounds.width / 2, reach = r * 0.72; var x = (p.x - r) / reach, y = (p.y - r) / reach; let l = hypot(x, y); if l > 1 { x /= l; y /= l }
        knob.center = CGPoint(x: r + x * r * 0.58, y: r + y * r * 0.58); move(Float(x), Float(-y)) }
    override func touchesBegan(_ t: Set<UITouch>, with e: UIEvent?) { let now = CACurrentMediaTime(); if now - last < 0.3 { click(true) }; last = now; at(t) }
    override func touchesMoved(_ t: Set<UITouch>, with e: UIEvent?) { at(t) }
    override func touchesEnded(_ t: Set<UITouch>, with e: UIEvent?) { knob.center = CGPoint(x: bounds.midX, y: bounds.midY); move(0, 0); click(false) }
    override func touchesCancelled(_ t: Set<UITouch>, with e: UIEvent?) { touchesEnded(t, with: e) }
}
/// One finger slides over all eight directions.
private final class Cross: UIView {
    let press: (UInt16) -> Void; private let shape = CAShapeLayer()
    init(press: @escaping (UInt16) -> Void) { self.press = press; super.init(frame: .zero); shape.fillColor = glass.cgColor; shape.strokeColor = edge.cgColor; shape.lineWidth = 1.5; shape.lineJoin = .round; layer.addSublayer(shape)
        for (s, x, y) in [("chevron.up", 0.5, 0.17), ("chevron.down", 0.5, 0.83), ("chevron.left", 0.17, 0.5), ("chevron.right", 0.83, 0.5)] { let i = UIImageView(image: UIImage(systemName: s, withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold))); i.tintColor = .white; i.layer.setValue([x, y], forKey: "at"); addSubview(i) }
        accessibilityLabel = "D-pad"; isAccessibilityElement = true }
    required init?(coder: NSCoder) { nil }
    override func layoutSubviews() { super.layoutSubviews(); let s = bounds.width, a = s / 3, p = UIBezierPath(); let c: [(CGFloat, CGFloat)] = [(a, 0), (2 * a, 0), (2 * a, a), (s, a), (s, 2 * a), (2 * a, 2 * a), (2 * a, s), (a, s), (a, 2 * a), (0, 2 * a), (0, a), (a, a)]
        p.move(to: CGPoint(x: c[0].0, y: c[0].1)); c.dropFirst().forEach { p.addLine(to: CGPoint(x: $0.0, y: $0.1)) }; p.close(); shape.path = p.cgPath
        for i in subviews { if let q = i.layer.value(forKey: "at") as? [Double] { i.center = CGPoint(x: s * q[0], y: s * q[1]) } } }
    private func at(_ t: Set<UITouch>) { guard let p = t.first?.location(in: self) else { return }; let x = p.x - bounds.midX, y = p.y - bounds.midY, l = hypot(x, y); var b: UInt16 = 0
        if l > bounds.width * 0.10 { if x > l * 0.38 { b |= Xbox.right.rawValue }; if x < -l * 0.38 { b |= Xbox.left.rawValue }; if y > l * 0.38 { b |= Xbox.down.rawValue }; if y < -l * 0.38 { b |= Xbox.up.rawValue } }; press(b) }
    override func touchesBegan(_ t: Set<UITouch>, with e: UIEvent?) { at(t) }
    override func touchesMoved(_ t: Set<UITouch>, with e: UIEvent?) { at(t) }
    override func touchesEnded(_ t: Set<UITouch>, with e: UIEvent?) { press(0) }
    override func touchesCancelled(_ t: Set<UITouch>, with e: UIEvent?) { press(0) }
}

/// Lies over the game. Touches that hit no control go through to the game, as a mouse.
final class GameOverlay: UIView {
    private let pad = UIView(), speed = SpeedView(), more = UIButton(type: .system); private var keys: [String: UIView] = [:]
    private var hub: PadHub { PadHub.shared }
    init() {
        super.init(frame: .zero); isMultipleTouchEnabled = true; pad.isMultipleTouchEnabled = true; addSubview(pad); addSubview(speed); addSubview(more)
        func key(_ id: String, _ text: String?, symbol: String? = nil, _ color: UIColor = .white, _ b: Xbox) { put(id, Key(text, symbol: symbol, color: color, name: id) { on in var s = PadHub.shared.touch; if on { s.buttons |= b.rawValue } else { s.buttons &= ~b.rawValue }; PadHub.shared.touch = s }) }
        key("A", "A", UIColor(red: 0.55, green: 0.88, blue: 0.42, alpha: 1), .a); key("B", "B", UIColor(red: 1.0, green: 0.45, blue: 0.42, alpha: 1), .b); key("X", "X", UIColor(red: 0.46, green: 0.72, blue: 1, alpha: 1), .x); key("Y", "Y", UIColor(red: 1, green: 0.84, blue: 0.35, alpha: 1), .y)
        key("LB", "LB", .white, .lb); key("RB", "RB", .white, .rb); key("View", nil, symbol: "rectangle.on.rectangle", .white, .view); key("Menu", nil, symbol: "line.3.horizontal", .white, .menu)
        put("LT", Key("LT", name: "LT") { PadHub.shared.touch.lt = $0 ? 255 : 0 }); put("RT", Key("RT", name: "RT") { PadHub.shared.touch.rt = $0 ? 255 : 0 })
        func click(_ b: Xbox) -> (Bool) -> Void { { on in if on { PadHub.shared.touch.buttons |= b.rawValue } else { PadHub.shared.touch.buttons &= ~b.rawValue } } }
        put("L", Stick(name: "Left stick", move: { PadHub.shared.touch.lx = PadHub.axis($0); PadHub.shared.touch.ly = PadHub.axis($1) }, click: click(.l3))); put("R", Stick(name: "Right stick", move: { PadHub.shared.touch.rx = PadHub.axis($0); PadHub.shared.touch.ry = PadHub.axis($1) }, click: click(.r3)))
        put("D", Cross { b in PadHub.shared.touch.buttons = PadHub.shared.touch.buttons & ~0x000F | b })
        more.setImage(UIImage(systemName: "ellipsis"), for: .normal); more.tintColor = .white; more.backgroundColor = glass; more.layer.cornerRadius = 16; more.accessibilityLabel = "Options"; more.showsMenuAsPrimaryAction = true
        hub.changed = { [weak self] in self?.apply() }; hub.start(); apply()
    }
    required init?(coder: NSCoder) { nil }
    private func put(_ id: String, _ v: UIView) { keys[id] = v; pad.addSubview(v) }

    private func apply() {
        let s = GameSettings.shared, on = s.touch && hub.real == nil
        if !on { hub.touch = PadState() }
        hub.touchOn = on; pad.isHidden = !on; pad.alpha = CGFloat(s.opacity) / 100; speed.level = s.overlay
        more.menu = UIMenu(children: [
            UIMenu(title: "Performance overlay", image: UIImage(systemName: "speedometer"), children: GameSettings.Overlay.allCases.map { o in UIAction(title: o.name, state: s.overlay == o ? .on : .off) { [weak self] _ in s.overlay = o; self?.apply() } }),
            UIAction(title: "Touch controls", image: UIImage(systemName: "gamecontroller"), attributes: hub.real == nil ? [] : .disabled, state: on ? .on : .off) { [weak self] _ in s.touch.toggle(); self?.apply() },
            UIMenu(title: "Controls opacity", image: UIImage(systemName: "circle.lefthalf.filled"), children: [40, 70, 100].map { v in UIAction(title: "\(v)%", state: s.opacity == v ? .on : .off) { [weak self] _ in s.opacity = v; self?.apply() } })])
        setNeedsLayout()
    }
    override func hitTest(_ p: CGPoint, with e: UIEvent?) -> UIView? { let v = super.hitTest(p, with: e); return v === self || v === pad || v === speed ? nil : v }

    override func layoutSubviews() {
        super.layoutSubviews(); pad.frame = bounds
        let i = safeAreaInsets, w = bounds.width, h = bounds.height, wide = w > h * 1.15, side = max(i.left, i.right, 16) + 4, l = side, r = w - side, low = h - max(i.bottom, 14) - 4
        // u: one round button. Sized for thumbs, smaller only where the screen is.
        let u = min(58, wide ? h * 0.145 : w * 0.140), stick = u * 2.25, dpad = u * 2.05
        func at(_ id: String, _ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ b: CGFloat? = nil) { keys[id]?.bounds = CGRect(x: 0, y: 0, width: a, height: b ?? a); keys[id]?.center = CGPoint(x: x, y: y) }
        func face(_ x: CGFloat, _ y: CGFloat) { let d = u * 0.92; at("A", x, y + d, u); at("B", x + d, y, u); at("X", x - d, y, u); at("Y", x, y - d, u) }
        let pw = u * 1.45, ph = u * 0.80
        if wide {     // as on the controller: left stick above the cross, letters above the right stick
            let top = max(i.top, 10) + ph / 2
            at("LT", l + pw / 2, top, pw, ph); at("LB", l + pw * 1.60, top, pw, ph); at("RT", r - pw / 2, top, pw, ph); at("RB", r - pw * 1.60, top, pw, ph)
            at("L", l + stick / 2 + 4, low - dpad * 0.72 - stick * 0.62, stick); at("D", l + stick + dpad * 0.52, low - dpad / 2, dpad)
            face(r - u * 1.45, low - stick * 0.62 - u * 1.55); at("R", r - u * 2.9 - stick * 0.42, low - stick / 2, stick)
            at("View", w / 2 - u * 0.75, low - u * 0.32, u * 0.78, u * 0.62); at("Menu", w / 2 + u * 0.75, low - u * 0.32, u * 0.78, u * 0.62)
        } else {      // held upright: everything in reach of the thumbs, under the picture
            let y = low - stick / 2 - 6
            at("D", l + dpad / 2, y, dpad); at("R", r - stick / 2, y, stick); let y2 = y - stick * 0.5 - u * 1.75
            at("L", l + stick / 2, y2, stick); face(r - u * 1.45, y2); let y3 = y2 - u * 1.42 - ph * 0.85
            at("LT", l + pw / 2, y3, pw, ph); at("LB", l + pw * 1.58, y3, pw, ph); at("RT", r - pw / 2, y3, pw, ph); at("RB", r - pw * 1.58, y3, pw, ph)
            at("View", w / 2 - u * 0.10, y + u * 0.55, u * 0.70, u * 0.60); at("Menu", w / 2 - u * 0.10, y - u * 0.35, u * 0.70, u * 0.60)
        }
        more.bounds = CGRect(x: 0, y: 0, width: 44, height: 32); more.center = CGPoint(x: w / 2, y: max(i.top, 8) + 16)
        let z = speed.fit; speed.frame = CGRect(x: wide ? w / 2 - 34 - z.width : l, y: max(i.top, 8), width: z.width, height: z.height)
    }
}

/// Frames, processor, memory, heat and battery, once a second.
final class SpeedView: UIView {
    var level = GameSettings.Overlay.off { didSet { isHidden = level == .off; graph.isHidden = level != .full; if level != oldValue { tick(first: true) } } }
    private let label = UILabel(), graph = Graph(); private var last: (UInt32, Double, Double)?; private var timer: Timer?
    override init(frame: CGRect) {
        super.init(frame: frame); isHidden = true; isUserInteractionEnabled = false; backgroundColor = UIColor(white: 0, alpha: 0.55); layer.cornerRadius = 8
        label.numberOfLines = 0; label.lineBreakMode = .byClipping; label.setContentCompressionResistancePriority(.required, for: .horizontal); label.textColor = .white; label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        let s = UIStackView(arrangedSubviews: [label, graph]); s.axis = .vertical; s.spacing = 4; s.translatesAutoresizingMaskIntoConstraints = false; addSubview(s)
        NSLayoutConstraint.activate([s.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8), s.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8), s.topAnchor.constraint(equalTo: topAnchor, constant: 5), s.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5), graph.heightAnchor.constraint(equalToConstant: 26), graph.widthAnchor.constraint(greaterThanOrEqualToConstant: 120)])
        UIDevice.current.isBatteryMonitoringEnabled = true
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
    }
    required init?(coder: NSCoder) { nil }
    var fit: CGSize { let t = label.sizeThatFits(CGSize(width: 400, height: 400)); return CGSize(width: max(ceil(t.width), graph.isHidden ? 0 : 120) + 16, height: ceil(t.height) + 10 + (graph.isHidden ? 0 : 30)) }
    private static func processor() -> Double { var u = rusage(); getrusage(RUSAGE_SELF, &u); return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6 }
    private static func memory() -> Double { var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }; return r == KERN_SUCCESS ? Double(i.phys_footprint) : 0 }
    private func tick(first: Bool = false) {
        guard level != .off else { last = nil; return }
        let now = (palPictures(), CACurrentMediaTime(), Self.processor()), wait = palLongestWait(); defer { last = now }
        guard let l = last, now.1 - l.1 > 0.3 else { if label.text == nil { label.text = "FPS –" }; return }
        let dt = now.1 - l.1, fps = Double(now.0 &- l.0) / dt; graph.add(fps)
        var t = String(format: "FPS %.0f", fps)
        if level == .full {
            let used = Self.memory(), heat = ["Cool", "Warm", "Hot", "Very hot"][min(3, ProcessInfo.processInfo.thermalState.rawValue)], b = UIDevice.current.batteryLevel
            if GameSettings.shared.smooth { t += "  (Frame Generation)" }
            t += String(format: "\nSlowest frame %.0f ms\nCPU %.1f of %d cores\nMemory %.1f of %.1f GB\nPhone %@", wait, (now.2 - l.2) / dt, ProcessInfo.processInfo.activeProcessorCount, used / 1_073_741_824, (used + Double(memoryLeft())) / 1_073_741_824, heat)
            if b >= 0 { t += String(format: "\nBattery %.0f%%", b * 100) }
        }
        label.text = t; superview?.setNeedsLayout()
    }
    /// The last minute of frames per second; the line is 60.
    private final class Graph: UIView {
        private var v: [Double] = []; override init(frame: CGRect) { super.init(frame: frame); isOpaque = false; backgroundColor = .clear }
        required init?(coder: NSCoder) { nil }
        func add(_ x: Double) { v.append(x); if v.count > 60 { v.removeFirst() }; setNeedsDisplay() }
        override func draw(_ r: CGRect) { let y = { (f: Double) in r.height - 1 - CGFloat(min(f, 66) / 66) * (r.height - 2) }, g = UIBezierPath(); g.move(to: CGPoint(x: 0, y: y(60))); g.addLine(to: CGPoint(x: r.width, y: y(60))); UIColor(white: 1, alpha: 0.25).setStroke(); g.stroke()
            guard v.count > 1 else { return }; let p = UIBezierPath(); for (n, f) in v.enumerated() { let q = CGPoint(x: r.width * CGFloat(n) / 59, y: y(f)); n == 0 ? p.move(to: q) : p.addLine(to: q) }; p.lineWidth = 1.5; UIColor(red: 0.45, green: 0.9, blue: 0.6, alpha: 1).setStroke(); p.stroke() }
    }
}
