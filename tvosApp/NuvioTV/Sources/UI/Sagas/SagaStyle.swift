import SwiftUI
import UIKit
import ImageIO

/*
 * El aspecto de los mapas de Doomsday (tjklint/jellyfin-doomsday, GPL-3.0) como lo hace Nuvio One y AIO:
 * todo va en las unidades del diseño, una pantalla mide 1440 × 810 de ellas, sea cual sea la tele.
 */

/// Una unidad del diseño en puntos de la pantalla.
enum SagaUnit {
    static let k: CGFloat = max(UIScreen.main.bounds.width, 1) / SagaPage.width
}

extension CGFloat { var u: CGFloat { self * SagaUnit.k } }
extension Double { var u: CGFloat { CGFloat(self) * SagaUnit.k } }
extension Int { var u: CGFloat { CGFloat(self) * SagaUnit.k } }

extension Color {
    init(sagaRGB rgb: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255,
            opacity: opacity
        )
    }
}

enum SagaColors {
    static let ink = Color(sagaRGB: 0x0A0A0B)
    static let ink2 = Color(sagaRGB: 0x111113)
    static let ink3 = Color(sagaRGB: 0x19191C)
    static let line = Color.white.opacity(0.1)
    static let lineStrong = Color.white.opacity(0.22)
    static let text = Color(sagaRGB: 0xF5F5F4)
    static let soft = Color(sagaRGB: 0xB9B9B5)
    static let muted = Color(sagaRGB: 0xA3A3A0)
    static let doom = Color(sagaRGB: 0x5CE39A)

    static func luminance(_ rgb: UInt32) -> Double {
        func channel(_ v: UInt32) -> Double {
            let c = Double(v) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel((rgb >> 16) & 0xFF) + 0.7152 * channel((rgb >> 8) & 0xFF) + 0.0722 * channel(rgb & 0xFF)
    }

    /// El color de las letras sobre un fondo del color de la saga.
    static func on(_ rgb: UInt32) -> Color { luminance(rgb) > 0.3 ? ink : .white }
}

enum SagaFonts {
    /// Big Shoulders Display (OFL 1.1), la letra angosta de los mapas.
    static let displayName = "BigShouldersDisplayThin-ExtraBold"
    private static var registered = false

    /// Por si la app no la registró desde su Info.plist.
    static func registerIfNeeded() {
        guard !registered else { return }
        registered = true
        if UIFont(name: displayName, size: 12) != nil { return }
        if let url = Bundle.main.url(forResource: "big_shoulders_display", withExtension: "ttf") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    static func display(_ size: CGFloat) -> Font {
        registerIfNeeded()
        return .custom(displayName, fixedSize: size.u)
    }

    static func body(_ size: CGFloat, bold: Bool = false) -> Font {
        .system(size: size.u, weight: bold ? .semibold : .regular)
    }
}

/// Títulos y etiquetas: mayúsculas angostas y gruesas.
struct SagaDisplayText: View {
    let text: String
    let size: CGFloat
    var color: Color = SagaColors.text
    var spacing: CGFloat = 0
    var line: CGFloat = 1.05
    var align: TextAlignment = .leading
    var maxLines: Int = 1

    init(_ text: String, _ size: CGFloat, color: Color = SagaColors.text, spacing: CGFloat = 0, line: CGFloat = 1.05, align: TextAlignment = .leading, maxLines: Int = 1) {
        self.text = text
        self.size = size
        self.color = color
        self.spacing = spacing
        self.line = line
        self.align = align
        self.maxLines = maxLines
    }

    var body: some View {
        Text(text.uppercased())
            .font(SagaFonts.display(size))
            .kerning((size * spacing).u)
            .lineSpacing(max(0, (size * line - size * 1.2)).u)
            .foregroundColor(color)
            .multilineTextAlignment(align)
            .lineLimit(maxLines)
            .truncationMode(.tail)
    }
}

struct SagaBodyText: View {
    let text: String
    let size: CGFloat
    var color: Color = SagaColors.muted
    var bold: Bool = false
    var align: TextAlignment = .leading
    var maxLines: Int = 1

    init(_ text: String, _ size: CGFloat, color: Color = SagaColors.muted, bold: Bool = false, align: TextAlignment = .leading, maxLines: Int = 1) {
        self.text = text
        self.size = size
        self.color = color
        self.bold = bold
        self.align = align
        self.maxLines = maxLines
    }

    var body: some View {
        Text(text)
            .font(SagaFonts.body(size, bold: bold))
            .foregroundColor(color)
            .multilineTextAlignment(align)
            .lineLimit(maxLines)
    }
}

/// El curvado de los mapas (Nuvio One): rápido al principio y suave al llegar.
extension Animation {
    static func sagaRoad(_ duration: Double = 0.42) -> Animation { .timingCurve(0.16, 1, 0.3, 1, duration: duration) }
}

// MARK: - Imágenes

/// Las imágenes ya leídas, del tamaño en que se dibujan.
final class SagaImageCache {
    static let shared = SagaImageCache()
    private let cache = NSCache<NSString, UIImage>()
    private let failed = NSCache<NSString, NSNumber>()

    init() { cache.countLimit = 260 }

    func image(_ url: String, px: Int) -> UIImage? { cache.object(forKey: "\(px)|\(url)" as NSString) }
    func hasFailed(_ url: String) -> Bool { failed.object(forKey: url as NSString) != nil }

    func load(_ url: String, px: Int) async -> UIImage? {
        if let hit = image(url, px: px) { return hit }
        if hasFailed(url) { return nil }
        let u: URL = url.hasPrefix("/") ? URL(fileURLWithPath: url) : (URL(string: url) ?? URL(fileURLWithPath: url))
        let data: Data?
        if u.isFileURL {
            data = try? Data(contentsOf: u)
        } else {
            var request = URLRequest(url: u)
            request.timeoutInterval = 15
            if let result = try? await URLSession.shared.data(for: request), ((result.1 as? HTTPURLResponse)?.statusCode ?? 200) < 400 {
                data = result.0
            } else {
                data = nil
            }
        }
        guard let data, let img = Self.downsample(data, px: px) else {
            failed.setObject(1, forKey: url as NSString)
            return nil
        }
        cache.setObject(img, forKey: "\(px)|\(url)" as NSString)
        return img
    }

    private static func downsample(_ data: Data, px: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return UIImage(data: data)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(64, px),
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return UIImage(data: data) }
        return UIImage(cgImage: cg)
    }
}

/// Una imagen de internet (o un archivo de la app). Si no hay o no carga se intenta [fallback] y, si tampoco, se avisa con [onMissing].
struct SagaImage: View {
    let url: String?
    var fallback: String? = nil
    var grey: Bool = false
    var fit: Bool = false
    var alignment: Alignment = .center
    /// El lado largo con que se dibuja, en unidades del diseño.
    var length: CGFloat = 400
    var onMissing: () -> Void = {}

    @State private var image: UIImage?

    init(url: String?, fallback: String? = nil, grey: Bool = false, fit: Bool = false, alignment: Alignment = .center, length: CGFloat = 400, onMissing: @escaping () -> Void = {}) {
        self.url = url
        self.fallback = fallback
        self.grey = grey
        self.fit = fit
        self.alignment = alignment
        self.length = length
        self.onMissing = onMissing
    }

    private var px: Int { Int((length.u * UIScreen.main.scale).rounded(.up)) }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: alignment) {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: fit ? .fit : .fill)
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: alignment)
                        .saturation(grey ? 0 : 1)
                        .brightness(grey ? -0.1 : 0)
                        .clipped()
                        .transition(.opacity)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: alignment)
        }
        .task(id: (url ?? "") + "|" + (fallback ?? "")) { await load() }
    }

    private func load() async {
        let first = url ?? fallback
        guard let first else {
            image = nil
            onMissing()
            return
        }
        if let hit = SagaImageCache.shared.image(first, px: px) {
            image = hit
            return
        }
        if let img = await SagaImageCache.shared.load(first, px: px) {
            withAnimation(.easeOut(duration: 0.2)) { image = img }
            return
        }
        if let fallback, fallback != first, let img = await SagaImageCache.shared.load(fallback, px: px) {
            withAnimation(.easeOut(duration: 0.2)) { image = img }
            return
        }
        onMissing()
    }
}

/// El emblema de la saga (SVG de game-icons.net, CC BY 3.0), pintado con [style].
struct SagaEmblem<S: ShapeStyle>: View {
    let name: String
    let size: CGFloat
    let style: S

    private var assetName: String {
        UIImage(named: "saga-emblem-\(name)") != nil ? "saga-emblem-\(name)" : "saga-emblem-\(FranchisePackParser.defaultEmblem)"
    }

    var body: some View {
        Image(assetName)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .foregroundStyle(style)
            .frame(width: size.u, height: size.u)
    }
}

/// El resaltado del control: un aro blanco, separado del elemento.
struct SagaFocusRing: ViewModifier {
    let focused: Bool
    let radius: CGFloat
    var gap: CGFloat = 4

    func body(content: Content) -> some View {
        content.overlay {
            if focused {
                RoundedRectangle(cornerRadius: (radius + gap + 2).u, style: .continuous)
                    .stroke(Color.white, lineWidth: 4.u)
                    .padding(-(gap + 2).u)
                    .allowsHitTesting(false)
            }
        }
    }
}

extension View {
    func sagaFocusRing(_ focused: Bool, radius: CGFloat, gap: CGFloat = 4) -> some View {
        modifier(SagaFocusRing(focused: focused, radius: radius, gap: gap))
    }
}

struct SagaRoadButton: View {
    let text: String
    let focused: Bool
    var fill: UInt32? = nil
    var playIcon = false

    var body: some View {
        let ink: Color = fill.map(SagaColors.on) ?? SagaColors.text
        let shape = RoundedRectangle(cornerRadius: 4.u, style: .continuous)
        HStack(spacing: 10.u) {
            if playIcon {
                SagaPlayTriangle().fill(ink).frame(width: 15.u, height: 15.u)
            }
            SagaDisplayText(text, 20, color: ink, spacing: 0.08)
        }
        .padding(.horizontal, 26.u)
        .frame(height: 52.u)
        .background(shape.fill(fill.map { Color(sagaRGB: $0) } ?? Color(sagaRGB: 0x18181A, opacity: 0.8)))
        .overlay(shape.stroke(fill.map { Color(sagaRGB: $0) } ?? SagaColors.lineStrong, lineWidth: 1.u))
        .sagaFocusRing(focused, radius: 4)
        .scaleEffect(focused ? 1.04 : 1)
        .animation(.sagaRoad(0.28), value: focused)
    }
}

struct SagaPlayTriangle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * 0.15, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.15, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// Una palomita.
struct SagaTick: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let s = r.width
        p.move(to: CGPoint(x: r.minX + s * 0.12, y: r.minY + s * 0.52))
        p.addLine(to: CGPoint(x: r.minX + s * 0.40, y: r.minY + s * 0.80))
        p.addLine(to: CGPoint(x: r.minX + s * 0.90, y: r.minY + s * 0.20))
        return p
    }
}

/// El candado de las paradas a las que aún no llegas.
struct SagaLock: View {
    var body: some View {
        ZStack {
            Circle().fill(SagaColors.ink.opacity(0.8))
            Circle().stroke(Color.white.opacity(0.35), lineWidth: 1.5.u)
            Canvas { ctx, size in
                let k = size.width / 50
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let body = Path(roundedRect: CGRect(x: c.x - 9 * k, y: c.y - 2 * k, width: 18 * k, height: 14 * k), cornerRadius: 2.5 * k)
                var shackle = Path()
                shackle.move(to: CGPoint(x: c.x - 5.5 * k, y: c.y - 2 * k))
                shackle.addLine(to: CGPoint(x: c.x - 5.5 * k, y: c.y - 7 * k))
                shackle.addCurve(to: CGPoint(x: c.x + 5.5 * k, y: c.y - 7 * k), control1: CGPoint(x: c.x - 5.5 * k, y: c.y - 14.5 * k), control2: CGPoint(x: c.x + 5.5 * k, y: c.y - 14.5 * k))
                shackle.addLine(to: CGPoint(x: c.x + 5.5 * k, y: c.y - 2 * k))
                let style = StrokeStyle(lineWidth: 2.6 * k, lineCap: .round)
                ctx.stroke(body, with: .color(.white), style: style)
                ctx.stroke(shackle, with: .color(.white), style: style)
            }
        }
        .frame(width: 50.u, height: 50.u)
    }
}

/// Los puntitos de imprenta de un cómic, como un mosaico.
enum SagaDots {
    static let tile: UIImage = {
        let side = max(3, Int(7.u.rounded()))
        let r = max(0.8, 1.1.u)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        return renderer.image { ctx in
            UIColor(white: 1, alpha: 0.16).setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: CGFloat(side) / 2 - r, y: CGFloat(side) / 2 - r, width: r * 2, height: r * 2))
        }
    }()

    static var view: some View {
        Image(uiImage: tile).resizable(resizingMode: .tile)
    }
}
