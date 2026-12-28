// The menu's picture and logo: the game's official art (aot/menu/art.sh puts it in the app).
import SwiftUI

extension Color {
    init(_ hex: UInt32, _ alpha: Double = 1) { self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, opacity: alpha) }
}
enum Art { static let hero = UIImage(named: "hero.jpg"), logo = UIImage(named: "logo.png") }

/// The wide key art fills the screen and slowly moves from side to side, so a tall phone gets to see all of it.
struct Backdrop: View {
    var still = false
    @State private var far = false
    var body: some View {
        GeometryReader { g in
            if let hero = Art.hero {
                let k = max(g.size.height / hero.size.height, g.size.width / hero.size.width), w = hero.size.width * k, room = w - g.size.width
                Image(uiImage: hero).resizable().frame(width: w, height: hero.size.height * k).offset(x: -room * (far ? 0.97 : 0.06)).frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                    .onAppear { if !still { withAnimation(.easeInOut(duration: 45).repeatForever(autoreverses: true)) { far = true } } }
            } else { LinearGradient(colors: [Color(0x2B7FB8), Color(0x0A2C36)], startPoint: .top, endPoint: .bottom) }
            LinearGradient(stops: [.init(color: .black.opacity(0.45), location: 0), .init(color: .clear, location: 0.32), .init(color: .clear, location: 0.55), .init(color: .black.opacity(0.75), location: 1)], startPoint: .top, endPoint: .bottom)
        }.clipped().ignoresSafeArea().accessibilityHidden(true)
    }
}
struct Logo: View {
    var width: CGFloat
    var body: some View { Group { if let l = Art.logo { Image(uiImage: l).resizable().scaledToFit() } else { Text(GameConfig.name).font(.largeTitle.bold()).foregroundStyle(.white) } }.frame(width: width).shadow(color: .black.opacity(0.55), radius: 14, y: 4).accessibilityLabel(GameConfig.name).accessibilityAddTraits(.isHeader) }
}
