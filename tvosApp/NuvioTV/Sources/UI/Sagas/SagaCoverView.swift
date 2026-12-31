import SwiftUI

/// Medidas de la portada de una saga en su diseño (se dibuja escalada al tamaño de las tarjetas).
enum SagaCoverSize {
    static let w: CGFloat = 188
    static let h: CGFloat = 282
}

/// La portada de una saga: su emblema con la luz de su color, su nombre o logo y su camino, encendido hasta donde vas.
struct SagaCoverArt: View {
    let pack: FranchisePack
    let line: String
    let part: Double
    /// Encima, en letra pequeña: «Saga» (en la búsqueda y en la ficha).
    var kicker: String? = nil

    var body: some View {
        GeometryReader { proxy in
            let k = proxy.size.width / SagaCoverSize.w
            SagaCoverArtBody(pack: pack, line: line, part: part, kicker: kicker, k: k)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background(SagaColors.ink3)
    }
}

private struct SagaCoverArtBody: View {
    let pack: FranchisePack
    let line: String
    let part: Double
    let kicker: String?
    let k: CGFloat

    @State private var writtenName = false

    private var accent: Color { Color(sagaRGB: pack.accent) }
    private var logo: URL? { SagaArt.logo(pack) }

    var body: some View {
        ZStack(alignment: .top) {
            Canvas { ctx, size in
                let scale = size.width / SagaCoverSize.w
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(sagaRGB: blend(0x0A0A0B, pack.accent, 0.09))))
                let glow = Gradient(colors: [accent.opacity(0.44), .clear])
                ctx.fill(
                    Path(CGRect(origin: .zero, size: size)),
                    with: .radialGradient(glow, center: CGPoint(x: size.width / 2, y: size.height * 0.25), startRadius: 0, endRadius: size.height * 0.48)
                )
                var road = Path()
                road.move(to: CGPoint(x: 0, y: 262 * scale))
                road.addCurve(to: CGPoint(x: 78 * scale, y: 266 * scale), control1: CGPoint(x: 30 * scale, y: 254 * scale), control2: CGPoint(x: 48 * scale, y: 270 * scale))
                road.addCurve(to: CGPoint(x: 134 * scale, y: 253 * scale), control1: CGPoint(x: 108 * scale, y: 262 * scale), control2: CGPoint(x: 112 * scale, y: 250 * scale))
                road.addCurve(to: CGPoint(x: 188 * scale, y: 270 * scale), control1: CGPoint(x: 156 * scale, y: 256 * scale), control2: CGPoint(x: 166 * scale, y: 276 * scale))
                ctx.stroke(road, with: .color(Color(sagaRGB: 0x1C2322)), lineWidth: 10 * scale)
                ctx.stroke(road, with: .color(.white.opacity(0.3)), style: StrokeStyle(lineWidth: scale, dash: [5 * scale, 5 * scale]))
                if part > 0 {
                    ctx.stroke(road.trimmedPath(from: 0, to: min(part, 1)), with: .color(accent), style: StrokeStyle(lineWidth: 4 * scale, lineCap: .round))
                }
            }
            VStack(spacing: 0) {
                if let kicker {
                    Text(kicker.uppercased())
                        .font(.custom(SagaFonts.displayName, fixedSize: 15 * k))
                        .kerning(15 * k * 0.22)
                        .foregroundColor(accent)
                        .padding(.top, 10 * k)
                } else {
                    Spacer().frame(height: 18 * k)
                }
                SagaEmblemScaled(name: pack.emblem, size: (kicker == nil ? 84 : 74) * k)
                ZStack {
                    if logo == nil || writtenName {
                        nameText
                    } else if pack.id == "dceu" {
                        // la marca de DC sola podría ser cualquiera de sus mundos: se escribe también
                        VStack(spacing: 5 * k) {
                            SagaImage(url: logo?.absoluteString, fit: true, length: 120, onMissing: { writtenName = true })
                                .frame(width: 62 * k, height: 62 * k)
                            Text("EXTENDED UNIVERSE").font(.custom(SagaFonts.displayName, fixedSize: 23 * k)).foregroundColor(SagaColors.text)
                        }
                    } else {
                        SagaImage(url: logo?.absoluteString, fit: true, length: 240, onMissing: { writtenName = true })
                    }
                }
                .frame(width: (SagaCoverSize.w - 8) * k, height: 94 * k)
                .padding(.top, 6 * k)
                Rectangle().fill(accent).frame(width: 38 * k, height: 3 * k).padding(.top, 6 * k)
                Text(line.uppercased())
                    .font(.custom(SagaFonts.displayName, fixedSize: 17 * k))
                    .kerning(17 * k * 0.07)
                    .foregroundColor(Color(sagaRGB: 0xC4C9C6))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.top, 7 * k)
                    .padding(.horizontal, 6 * k)
            }
        }
        .onAppear { SagaFonts.registerIfNeeded() }
    }

    private var nameText: some View {
        let size: CGFloat = pack.name.count > 18 ? 24 : 30
        return Text(pack.name.uppercased())
            .font(.custom(SagaFonts.displayName, fixedSize: size * k))
            .foregroundColor(SagaColors.text)
            .multilineTextAlignment(.center)
            .lineLimit(3)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 8 * k)
    }

    private func blend(_ a: UInt32, _ b: UInt32, _ t: Double) -> UInt32 {
        func c(_ v: UInt32, _ s: UInt32) -> Double { Double((v >> s) & 0xFF) }
        func mix(_ s: UInt32) -> UInt32 { UInt32((c(a, s) * (1 - t) + c(b, s) * t).rounded()) << s }
        return mix(16) | mix(8) | mix(0)
    }
}

private struct SagaEmblemScaled: View {
    let name: String
    let size: CGFloat

    var body: some View {
        let asset = UIImage(named: "saga-emblem-\(name)") != nil ? "saga-emblem-\(name)" : "saga-emblem-\(FranchisePackParser.defaultEmblem)"
        Image(asset)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .foregroundStyle(LinearGradient(colors: [Color(sagaRGB: 0xB9CAC6), Color(sagaRGB: 0x4A5F5B)], startPoint: .top, endPoint: .bottom))
            .frame(width: size, height: size)
    }
}

/// La portada de una saga hecha título (fila del Inicio, búsqueda): la que dibuja una tarjeta de Nuvio con tipo «nuviosaga».
struct SagaMetaCoverArt: View {
    let meta: NuvioMeta
    @ObservedObject private var catalog = SagaCatalog.shared

    init(meta: NuvioMeta) { self.meta = meta }

    var body: some View {
        if let id = SagaMeta.packId(from: meta.id), let state = catalog.state, let pack = state.pack(id) {
            let cover = state.cover(pack)
            ZStack {
                Color(sagaRGB: pack.accent).opacity(0.12)
                SagaColors.ink3.opacity(0.9)
                SagaCoverArt(pack: pack, line: cover.progressLine, part: cover.part, kicker: meta.name.hasPrefix("Saga - ") ? "Saga" : nil)
                    .aspectRatio(SagaCoverSize.w / SagaCoverSize.h, contentMode: .fit)
            }
        } else {
            SagaColors.ink3
        }
    }
}
