#!/bin/bash
# The menu alone in the simulator, in seconds (no game): try.sh [device]. Uses the test app's own data, so a sign-in there counts.
set -eu; cd "$(dirname "$0")/../.."; D=${1:-}; O=build/menu; A=$O/Menu.app; M=$PWD/vendor/madeira-src/app/Madeira MENU=$PWD/aot/menu; source aot/menu/files.sh      # GAME=<id>: another game's name and art
mkdir -p $A; bash aot/menu/art.sh; cp $GAME_ART/app/* $A/; cat > $O/main.swift <<'S'
import UIKit
@_cdecl("winios_gamepad_set_state") func pad(_ i: Int32, _ s: UnsafeRawPointer?) { if let s { let b = s.load(as: PadState.self); if b != old { old = b; NSLog("PAD %04x lt %d rt %d L %d %d R %d %d", b.buttons, b.lt, b.rt, b.lx, b.ly, b.rx, b.ry) } } }
nonisolated(unsafe) var old = PadState()
@_cdecl("pal_pictures") func pics() -> UInt32 { let t = CACurrentMediaTime(); return UInt32(truncatingIfNeeded: Int(t * 57 + 3 * sin(t))) }
@_cdecl("pal_longest_wait") func wait() -> Double { 24 }
/// Looks like the real thing: a picture of the game with the controls over it.
final class Fake: UIViewController { let g = UIImageView(image: UIImage(named: "hero.jpg")), o = PalMenu.overlay(); override func viewDidLoad() { view.backgroundColor = .black; g.contentMode = .scaleAspectFill; g.clipsToBounds = true; view.addSubview(g); view.addSubview(o) }
    override func viewDidLayoutSubviews() { g.frame = PalMenu.picture(in: view.bounds, safe: view.safeAreaInsets); o.frame = view.bounds } }
final class Scene: UIResponder, UIWindowSceneDelegate { var window: UIWindow?
    func scene(_ s: UIScene, willConnectTo _: UISceneSession, options _: UIScene.ConnectionOptions) { let w = UIWindow(windowScene: s as! UIWindowScene); let game = ProcessInfo.processInfo.environment["PAGE"] == "game", c = game ? Fake() : UIViewController(); w.rootViewController = c; w.makeKeyAndVisible(); window = w
        if game { return }
        PalMenu.show(on: c) { print("play") }
        if let d = ProcessInfo.processInfo.environment["DEMO"] { CloudSaves.shared.pretend(d) }
        switch ProcessInfo.processInfo.environment["PAGE"] { case "settings": PalMenu.state.page = .settings; case "saves": PalMenu.state.page = .saves; case "start": PalMenu.state.starting = true; default: break } } }
final class Delegate: UIResponder, UIApplicationDelegate { func application(_: UIApplication, configurationForConnecting s: UISceneSession, options _: UIScene.ConnectionOptions) -> UISceneConfiguration { let c = UISceneConfiguration(name: "Main", sessionRole: s.role); c.delegateClass = Scene.self; return c } }
UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(Delegate.self))
S
source local.env; BID=${TEST_APP_ID:-com.example.aottest}; printf '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict><key>application-identifier</key><string>%s.%s</string></dict></plist>\n' "$TEAM_ID" "$BID" > $O/ident.plist   # the Keychain wants to know who asks
xcrun -sdk iphonesimulator swiftc -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __entitlements -Xlinker $O/ident.plist -target arm64-apple-ios18.0-simulator -Onone -D MENU_TRY -module-name Menu "${SWIFT_FILES[@]}" $O/main.swift -o $A/AotTest
cat > $A/Info.plist <<S
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleExecutable</key><string>AotTest</string><key>CFBundleIdentifier</key><string>$BID</string><key>CFBundleName</key><string>$GAME_NAME</string><key>CFBundleDisplayName</key><string>$GAME_NAME</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>0.2</string><key>CFBundleVersion</key><string>1</string><key>MinimumOSVersion</key><string>18.0</string><key>UIDeviceFamily</key><array><integer>1</integer><integer>2</integer></array><key>CFBundleIcons</key><dict><key>CFBundlePrimaryIcon</key><dict><key>CFBundleIconFiles</key><array><string>Icon</string></array></dict></dict><key>UILaunchScreen</key><dict/>
<key>UISupportedInterfaceOrientations</key><array><string>UIInterfaceOrientationPortrait</string><string>UIInterfaceOrientationLandscapeLeft</string><string>UIInterfaceOrientationLandscapeRight</string></array><key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict></dict></plist>
S
codesign -f -s - $A; xcrun simctl install "${D:-${SIMID:-booted}}" $A; echo installed
