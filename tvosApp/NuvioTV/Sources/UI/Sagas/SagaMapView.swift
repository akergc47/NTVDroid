import SwiftUI

/// Dónde estaba cada mapa abierto (la saga que se veía y lo resaltado) mientras hay una ficha encima:
/// al regresar con Menú/B se vuelve exactamente a esa parada.
enum SagaMapMemory {
    private static var counter = 0
    private static var shown: [Int: String] = [:]
    private static var focus: [Int: RoadFocus] = [:]
    private static var scroll: [Int: CGFloat] = [:]

    static func nextSession() -> Int {
        counter += 1
        return counter
    }

    static func shownPack(_ session: Int) -> String? { shown[session] }
    static func focus(_ session: Int) -> RoadFocus? { focus[session] }
    static func scroll(_ session: Int) -> CGFloat? { scroll[session] }

    static func remember(session: Int, pack: String, focus f: RoadFocus?) {
        shown[session] = pack
        focus[session] = f
    }

    static func remember(session: Int, scroll s: CGFloat) { scroll[session] = s }

    static func forgetScroll(_ session: Int) { scroll[session] = nil }
}

/**
 * El mapa de una saga, una ruta a la vez; las demás sagas son una fila de pestañas sobre él. Abierto desde la
 * ficha de un título, esa parada lleva «Esta película» y el mapa empieza resaltándola.
 */
struct SagaMapView: View {
    let request: SagaMapRequest
    let onOpen: (FranchiseStop) -> Void
    let onPlay: (FranchiseStop) -> Void
    let onBack: () -> Void

    @ObservedObject private var catalog = SagaCatalog.shared
    @State private var shown: String
    @State private var focus: RoadFocus?

    init(request: SagaMapRequest, onOpen: @escaping (FranchiseStop) -> Void, onPlay: @escaping (FranchiseStop) -> Void, onBack: @escaping () -> Void) {
        self.request = request
        self.onOpen = onOpen
        self.onPlay = onPlay
        self.onBack = onBack
        _shown = State(initialValue: SagaMapMemory.shownPack(request.session) ?? request.packId)
        _focus = State(initialValue: SagaMapMemory.focus(request.session))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            SagaColors.ink
            if let state = catalog.state {
                if let pack = state.pack(shown) {
                    let route = state.route(pack)
                    let stops = state.stops(pack, route: route)
                    let tabs = state.covers().map(\.pack)
                    let here = Set(request.here)
                    SagaMapStage(
                        session: request.session,
                        pack: pack, route: route, stops: stops, tabs: tabs, here: here,
                        focusCode: focus ?? stops.firstIndex(where: { $0.node.matches(here) }).map { RoadFocus.stop($0) },
                        onFocus: { f in
                            focus = f
                            SagaMapMemory.remember(session: request.session, pack: shown, focus: f)
                        },
                        onChangeSaga: { id in
                            shown = id
                            focus = .pack(id)
                            SagaMapMemory.forgetScroll(request.session)
                            SagaMapMemory.remember(session: request.session, pack: id, focus: .pack(id))
                        },
                        onOpen: onOpen,
                        onPlay: onPlay,
                        onBack: onBack
                    )
                    .id(pack.id)
                } else {
                    Color.clear.onAppear { onBack() }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            SagaMapHints()
        }
        .ignoresSafeArea()
        .onAppear { catalog.start() }
    }
}

private struct SagaMapHints: View {
    var body: some View {
        VStack {
            Spacer()
            HStack(spacing: 22.u) {
                Spacer()
                hint("Seleccionar", "Abrir")
                hint("▶︎❚❚", "Continuar ruta")
                hint("Menú", "Atrás")
            }
            .padding(.trailing, 58.u)
            .padding(.bottom, 26.u)
        }
        .allowsHitTesting(false)
    }

    private func hint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 8.u) {
            Text(key)
                .font(SagaFonts.body(13, bold: true))
                .foregroundColor(SagaColors.ink)
                .padding(.horizontal, 8.u)
                .padding(.vertical, 3.u)
                .background(RoundedRectangle(cornerRadius: 4.u).fill(SagaColors.text.opacity(0.9)))
            SagaBodyText(label, 15, color: SagaColors.soft)
        }
        .padding(.horizontal, 12.u)
        .padding(.vertical, 6.u)
        .background(Capsule().fill(SagaColors.ink.opacity(0.75)))
    }
}

/// Un botón del tamaño de la pantalla: recibe Seleccionar, las flechas y Menú; dibuja su contenido tal cual.
private struct SagaStageButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

private struct SagaMapStage: View {
    let session: Int
    let pack: FranchisePack
    let route: FranchiseRoute
    let stops: [FranchiseStop]
    let tabs: [FranchisePack]
    let here: Set<String>
    let focusCode: RoadFocus?
    let onFocus: (RoadFocus) -> Void
    let onChangeSaga: (String) -> Void
    let onOpen: (FranchiseStop) -> Void
    let onPlay: (FranchiseStop) -> Void
    let onBack: () -> Void

    @State private var scroll: CGFloat = 0
    /// Lo que se ve mientras la página corre: el tramo de antes y el de después, para no dejar huecos.
    @State private var trailScroll: CGFloat = 0
    @State private var didPlace = false
    @State private var trailTask: Task<Void, Never>?
    @FocusState private var stageFocused: Bool

    private var accent: UInt32 { pack.accent }
    private var next: FranchiseStop? { FranchiseProgress.nextUp(stops) }
    private var page: RoadPage { RoadPage(chapters: Road.chapters(stops, untitled: "La saga", finale: pack.finale), finale: pack.finale) }
    private var nav: RoadNavigator {
        RoadNavigator(hasContinue: next != nil, packs: tabs.map(\.id), routes: pack.routes.map(\.id), pack: pack.id, route: route.id, stopCount: stops.count)
    }
    private var focus: RoadFocus { focusCode.map(nav.valid) ?? nav.first }

    var body: some View {
        let page = self.page
        let focus = self.focus
        Button(action: { ok(focus) }) {
            SagaPageContent(
                page: page, pack: pack, route: route, stops: stops, tabs: tabs, next: next, here: here,
                focus: focus, scroll: scroll, trailScroll: trailScroll
            )
            .frame(width: SagaPage.width.u, height: SagaPage.height.u, alignment: .topLeading)
            .clipped()
        }
        .buttonStyle(SagaStageButtonStyle())
        .focused($stageFocused)
        .onMoveCommand { direction in
            switch direction {
            case .up: arrow(0, -1, page: page)
            case .down: arrow(0, 1, page: page)
            case .left: arrow(-1, 0, page: page)
            case .right: arrow(1, 0, page: page)
            @unknown default: break
            }
        }
        .onPlayPauseCommand {
            if let next {
                SagaSounds.select()
                onPlay(next)
            }
        }
        .onExitCommand { onBack() }
        .onAppear {
            stageFocused = true
            guard !didPlace else { return }
            didPlace = true
            let start = SagaMapMemory.scroll(session) ?? page.scroll(for: focus)
            scroll = min(start, page.maxScroll)
            trailScroll = scroll
        }
        .onChange(of: focus) { _, f in glide(to: page.scroll(for: f), page: page) }
        .onChange(of: stops.count) { _, _ in glide(to: page.scroll(for: focus), page: page) }
    }

    private func glide(to target: CGFloat, page: RoadPage) {
        let to = min(max(target, 0), page.maxScroll)
        guard abs(to - scroll) > 0.5 else { return }
        trailTask?.cancel()
        trailScroll = scroll
        withAnimation(.sagaRoad()) { scroll = to }
        SagaMapMemory.remember(session: session, scroll: to)
        trailTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 520_000_000)
            guard !Task.isCancelled else { return }
            trailScroll = scroll
        }
    }

    private func ok(_ f: RoadFocus) {
        SagaSounds.select()
        switch f {
        case .continueRoute:
            if let next { onPlay(next) }
        case .details:
            if let target = next ?? stops.last { onOpen(target) }
        case .pack(let id):
            if id != pack.id { onChangeSaga(id) }
        case .route(let id):
            if id != route.id {
                onFocus(f)
                SagaCatalog.shared.chooseRoute(pack: pack.id, route: id)
            }
        case .stop(let index):
            if stops.indices.contains(index) { onOpen(stops[index]) }
        }
    }

    private func arrow(_ dx: Int, _ dy: Int, page: RoadPage) {
        switch nav.move(focus, dx: dx, dy: dy) {
        case .to(let f):
            SagaSounds.move()
            onFocus(f)
        case .end:
            SagaSounds.move()
            glide(to: page.maxScroll, page: page)
        case .stay: break
        }
    }
}

/// La página entera, corrida [scroll] unidades hacia arriba. Solo se arma lo que está en pantalla o por entrar.
private struct SagaPageContent: View {
    let page: RoadPage
    let pack: FranchisePack
    let route: FranchiseRoute
    let stops: [FranchiseStop]
    let tabs: [FranchisePack]
    let next: FranchiseStop?
    let here: Set<String>
    let focus: RoadFocus
    let scroll: CGFloat
    let trailScroll: CGFloat

    private var bandTop: CGFloat { min(scroll, trailScroll) - 420 }
    private var bandBottom: CGFloat { max(scroll, trailScroll) + SagaPage.height + 620 }
    private func visible(_ y: CGFloat, _ h: CGFloat) -> Bool { y < bandBottom && y + h > bandTop }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if visible(0, RoadPage.heroH) {
                SagaHero(pack: pack, route: route, stops: stops, next: next, focus: focus)
                    .frame(width: SagaPage.width.u, height: RoadPage.heroH.u)
            }
            if visible(page.packsY, 200) {
                SagaPackTabs(tabs: tabs, pack: pack, focus: focus)
                    .offset(x: (Road.left - 10).u, y: (RoadPage.heroH + 12).u)
                SagaRouteTabs(pack: pack, route: route, focus: focus)
                    .offset(x: (Road.left - 8).u, y: (page.routesY - 8).u)
            }
            ForEach(Array(page.chapters.enumerated()), id: \.offset) { ci, chapter in
                chapterViews(ci, chapter)
            }
            if let ending = page.ending, visible(page.finaleY, RoadPage.finaleHeight(ending)) {
                SagaFinaleCard(finale: ending, out: false)
                    .offset(x: Road.left.u, y: page.finaleY.u)
            }
        }
        .frame(width: SagaPage.width.u, height: max(page.height, SagaPage.height).u, alignment: .topLeading)
        .offset(y: -scroll.u)
    }

    @ViewBuilder
    private func chapterViews(_ ci: Int, _ chapter: RoadChapter) -> some View {
        let cardY = page.cardY[ci]
        let top = page.roadY[ci]
        let more = page.continues(ci)
        if visible(cardY, RoadPage.cardHeight(chapter)) {
            Group {
                if let finale = chapter.finale {
                    SagaFinaleCard(finale: finale, out: true)
                } else {
                    SagaChapterCard(index: ci, chapter: chapter, accent: pack.accent)
                }
            }
            .offset(x: Road.left.u, y: cardY.u)
            .id("card-\(route.id)-\(ci)")
        }
        if visible(top, Road.height(count: chapter.stops.count, more: more)) {
            SagaRoadPiece(chapter: chapter, more: more, accent: pack.accent, from: bandTop - top, to: bandBottom - top)
                .offset(x: Road.left.u, y: top.u)
                .id("road-\(route.id)-\(ci)")
            ForEach(Array(chapter.stops.enumerated()), id: \.offset) { i, stop in
                let at = chapter.offset + i
                let x = Road.left + Road.x(at)
                let y = top + Road.y(i)
                if visible(y - 160, 320) {
                    SagaStopLabel(stop: stop, x: x, isNext: stop == next, accent: pack.accent)
                        .offset(y: (y - Road.tileH / 2).u)
                    SagaStopTile(
                        stop: stop, index: at, isNext: stop == next, focused: focus == .stop(at),
                        accent: pack.accent, here: stop.node.matches(here)
                    )
                    .offset(x: (x - Road.tileW / 2).u, y: (y - Road.tileH / 2).u)
                    .zIndex(focus == .stop(at) ? 2 : 1)
                }
            }
        }
    }
}

// MARK: - Arriba

private struct SagaHero: View {
    let pack: FranchisePack
    let route: FranchiseRoute
    let stops: [FranchiseStop]
    let next: FranchiseStop?
    let focus: RoadFocus

    @State private var noLogo = false

    var body: some View {
        let at = next ?? stops.last
        let n = at?.node
        let accent = Color(sagaRGB: pack.accent)
        ZStack(alignment: .bottomLeading) {
            SagaColors.ink2
            SagaImage(url: n.flatMap { SagaArt.url($0, kind: .background) }, fallback: pack.backdrop, alignment: .top, length: 1440)
            LinearGradient(stops: [
                .init(color: .clear, location: 0), .init(color: .clear, location: 0.45),
                .init(color: SagaColors.ink.opacity(0.6), location: 0.74), .init(color: SagaColors.ink, location: 1),
            ], startPoint: .top, endPoint: .bottom)
            LinearGradient(stops: [
                .init(color: SagaColors.ink.opacity(0.95), location: 0), .init(color: SagaColors.ink.opacity(0.72), location: 0.38),
                .init(color: SagaColors.ink.opacity(0.1), location: 0.75), .init(color: .clear, location: 1),
            ], startPoint: .leading, endPoint: .trailing)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    SagaDisplayText(pack.name, 18, color: SagaColors.muted, spacing: 0.18)
                    SagaDisplayText("  /  ", 18, color: accent)
                    SagaDisplayText(SagaText.spanish(route.name), 18, color: SagaColors.muted, spacing: 0.18)
                }
                badge.padding(.top, 14.u)
                titleView(n).padding(.top, 14.u)
                if let n {
                    SagaDisplayText([String(n.year), n.group.isEmpty ? nil : n.group, SagaText.part(n)].compactMap { $0 }.joined(separator: " · "), 21, color: SagaColors.soft, spacing: 0.1)
                        .padding(.top, 14.u)
                }
                if let at, at.status == .inProgress, let total = at.totalEpisodes {
                    HStack(spacing: 14.u) {
                        ZStack(alignment: .leading) {
                            Rectangle().fill(Color.white.opacity(0.2))
                            Rectangle().fill(accent).frame(width: 180.u * CGFloat(min(max(at.fraction, 0), 1)))
                        }
                        .frame(width: 180.u, height: 5.u)
                        SagaBodyText("\(at.watchedEpisodes) de \(total) episodios", 17, color: SagaColors.soft)
                    }
                    .padding(.top, 12.u)
                }
                HStack(spacing: 16.u) {
                    if next != nil {
                        SagaRoadButton(text: SagaText.continueLabel(next), focused: focus == .continueRoute, fill: pack.accent, playIcon: true)
                    }
                    SagaRoadButton(text: "Detalles", focused: focus == .details)
                }
                .padding(.top, 18.u)
                SagaRouteProgress(stops: stops, next: next, accent: pack.accent)
                    .padding(.top, 30.u)
            }
            .padding(.horizontal, 58.u)
            .padding(.bottom, 24.u)
        }
        .frame(width: SagaPage.width.u, height: RoadPage.heroH.u)
        .clipped()
    }

    private var badge: some View {
        let fill: UInt32 = next == nil ? 0xF5F5F4 : pack.accent
        let label: String
        if next == nil { label = "Completa" } else if next?.status == .inProgress { label = "Continúa" } else { label = "A continuación" }
        return SagaDisplayText(label, 18, color: SagaColors.on(fill), spacing: 0.16)
            .padding(EdgeInsets(top: 4.u, leading: 10.u, bottom: 3.u, trailing: 10.u))
            .background(Color(sagaRGB: fill))
    }

    @ViewBuilder
    private func titleView(_ n: FranchiseNode?) -> some View {
        if let n {
            if noLogo || n.imdb == nil {
                let long = n.title.count > 16
                SagaDisplayText(n.title, long ? 68 : 100, line: long ? 0.95 : 0.9, maxLines: 2)
                    .frame(width: 720.u, alignment: .leading)
            } else {
                SagaImage(url: SagaArt.url(n, kind: .logo), fit: true, alignment: .bottomLeading, length: 540, onMissing: { noLogo = true })
                    .frame(width: 540.u, height: 160.u)
                    .id(n.key)
            }
        }
    }
}

private struct SagaRouteProgress: View {
    let stops: [FranchiseStop]
    let next: FranchiseStop?
    let accent: UInt32

    var body: some View {
        let done = stops.filter(\.isWatched).count
        let cast = stops.reduce(0) { $0 + $1.node.introduces.count }
        let met = stops.filter(\.isWatched).reduce(0) { $0 + $1.node.introduces.count }
        let percent = Int((100 * Double(done) / Double(max(stops.count, 1))).rounded())
        HStack(alignment: .bottom, spacing: 28.u) {
            VStack(alignment: .leading, spacing: 10.u) {
                HStack(alignment: .lastTextBaseline, spacing: 14.u) {
                    SagaDisplayText("\(percent)%", 48, line: 0.9)
                    SagaBodyText("\(done) de \(stops.count) vistos", 17, color: SagaColors.soft)
                }
                Canvas { ctx, size in
                    guard !stops.isEmpty else { return }
                    let gap = 3.u
                    let w = (size.width - gap * CGFloat(stops.count - 1)) / CGFloat(stops.count)
                    let r = 2.u
                    for (i, s) in stops.enumerated() {
                        let x = CGFloat(i) * (w + gap)
                        let box = CGRect(x: x, y: 0, width: w, height: size.height)
                        switch s.status {
                        case .watched:
                            ctx.fill(Path(roundedRect: box, cornerRadius: r), with: .color(SagaColors.text))
                        case .inProgress:
                            ctx.fill(Path(roundedRect: box, cornerRadius: r), with: .color(.white.opacity(0.32)))
                            let part = CGRect(x: x, y: 0, width: w * CGFloat(min(max(s.fraction, 0.2), 0.9)), height: size.height)
                            ctx.fill(Path(roundedRect: part, cornerRadius: r), with: .color(Color(sagaRGB: accent)))
                        case .notStarted:
                            ctx.fill(Path(roundedRect: box, cornerRadius: r), with: .color(.white.opacity(0.16)))
                        }
                        if s == next {
                            let o = 3.u
                            ctx.stroke(Path(roundedRect: box.insetBy(dx: -o, dy: -o), cornerRadius: r), with: .color(Color(sagaRGB: accent)), lineWidth: 2.u)
                        }
                    }
                }
                .frame(height: 13.u)
            }
            .frame(maxWidth: .infinity)
            if cast > 0 {
                HStack(alignment: .lastTextBaseline, spacing: 6.u) {
                    SagaDisplayText("\(met)", 34, line: 0.9)
                    SagaDisplayText("de \(cast) personajes conocidos", 21, color: SagaColors.muted, spacing: 0.08)
                }
            }
        }
    }
}

/// Las x de cada pestaña de una fila, para mantener a la vista la resaltada.
private struct SagaTabXKey: PreferenceKey {
    static var defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

private struct SagaTabsRow<Content: View>: View {
    let width: CGFloat
    let target: String
    @ViewBuilder let content: Content
    @State private var xs: [String: CGFloat] = [:]
    @State private var contentWidth: CGFloat = 0

    var body: some View {
        let lead = 400.u
        let raw = (xs[target] ?? 0) - lead
        let maxShift = max(contentWidth - width.u, 0)
        let shift = min(max(raw, 0), maxShift)
        HStack(spacing: 0) { content }
            .fixedSize()
            .background(GeometryReader { g in Color.clear.preference(key: SagaTabWidthKey.self, value: g.size.width) })
            .coordinateSpace(name: "saga-tabs")
            .onPreferenceChange(SagaTabXKey.self) { xs = $0 }
            .onPreferenceChange(SagaTabWidthKey.self) { contentWidth = $0 }
            .offset(x: -shift)
            .animation(.sagaRoad(0.3), value: shift)
            .frame(width: width.u, alignment: .leading)
            .clipped()
    }
}

private struct SagaTabWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private extension View {
    func sagaTabX(_ id: String) -> some View {
        background(GeometryReader { g in
            Color.clear.preference(key: SagaTabXKey.self, value: [id: g.frame(in: .named("saga-tabs")).minX])
        })
    }
}

private struct SagaPackTabs: View {
    let tabs: [FranchisePack]
    let pack: FranchisePack
    let focus: RoadFocus

    var body: some View {
        let target: String = { if case .pack(let id) = focus { return id }; return pack.id }()
        SagaTabsRow(width: Road.width + 20, target: target) {
            HStack(spacing: 12.u) {
                ForEach(tabs, id: \.id) { p in
                    pill(p).sagaTabX(p.id)
                }
            }
            .padding(10.u)
        }
    }

    private func pill(_ p: FranchisePack) -> some View {
        let active = p.id == pack.id
        let color = Color(sagaRGB: p.accent)
        return HStack(spacing: 9.u) {
            SagaEmblem(name: p.emblem, size: 22, style: active ? color : SagaColors.muted)
            SagaDisplayText(p.shortName, 19, color: active ? SagaColors.text : SagaColors.muted, spacing: 0.06)
        }
        .padding(.leading, 12.u)
        .padding(.trailing, 17.u)
        .frame(height: 40.u)
        .background(Capsule().fill(active ? color.opacity(0.14) : .clear))
        .overlay(Capsule().stroke(active ? color : SagaColors.lineStrong, lineWidth: 1.u))
        .sagaFocusRing(focus == .pack(p.id), radius: 20)
    }
}

private struct SagaRouteTabs: View {
    let pack: FranchisePack
    let route: FranchiseRoute
    let focus: RoadFocus

    var body: some View {
        let target: String = { if case .route(let id) = focus { return id }; return route.id }()
        ZStack(alignment: .topLeading) {
            Rectangle().fill(SagaColors.line)
                .frame(width: Road.width.u, height: 1.u)
                .offset(x: 8.u, y: 63.u)
            SagaTabsRow(width: Road.width + 16, target: target) {
                HStack(spacing: 14.u) {
                    ForEach(pack.routes, id: \.id) { r in
                        tab(r).sagaTabX(r.id)
                    }
                }
                .padding(8.u)
            }
        }
    }

    private func tab(_ r: FranchiseRoute) -> some View {
        let active = r.id == route.id
        let on = focus == .route(r.id)
        return HStack(spacing: 9.u) {
            SagaDisplayText(SagaText.spanish(r.name), 26, color: active || on ? SagaColors.text : SagaColors.muted, spacing: 0.06)
            SagaBodyText("\(pack.nodes(of: r).count)", 15, bold: true)
        }
        .padding(.horizontal, 12.u)
        .frame(height: 56.u)
        .overlay(alignment: .bottom) {
            if active { Rectangle().fill(Color(sagaRGB: pack.accent)).frame(height: 3.u) }
        }
        .sagaFocusRing(on, radius: 4, gap: 0)
    }
}

// MARK: - Capítulos

private struct SagaChapterCard: View {
    let index: Int
    let chapter: RoadChapter
    let accent: UInt32
    @ObservedObject private var catalog = SagaCatalog.shared

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6.u, style: .continuous)
        let scene = chapter.stops.last?.node
        let years = chapter.stops.map(\.node.year)
        let lo = years.min() ?? 0
        let hi = years.max() ?? 0
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [SagaColors.ink3, SagaColors.ink], startPoint: .topLeading, endPoint: .bottomTrailing)
            SagaDots.view
            SagaImage(url: scene.flatMap { SagaArt.url($0, kind: .background) }, alignment: .top, length: 1144)
            LinearGradient(stops: [.init(color: .clear, location: 0.4), .init(color: SagaColors.ink.opacity(0.92), location: 1)], startPoint: .top, endPoint: .bottom)
            LinearGradient(stops: [
                .init(color: SagaColors.ink.opacity(0.94), location: 0), .init(color: SagaColors.ink.opacity(0.7), location: 0.45),
                .init(color: SagaColors.ink.opacity(0.35), location: 1),
            ], startPoint: .leading, endPoint: .trailing)
            VStack(alignment: .leading, spacing: 0) {
                SagaDisplayText(String(format: "Capítulo %02d", index + 1), 18, color: Color(sagaRGB: accent), spacing: 0.24)
                let n = chapter.title.count
                SagaDisplayText(chapter.title, n > 34 ? 56 : (n > 20 ? 84 : 112), line: 1)
                    .frame(height: 100.u, alignment: .leading)
                    .padding(.top, 6.u)
                facts([lo == hi ? "\(lo)" : "\(lo) – \(hi)", SagaText.titles(chapter.stops.count), "\(chapter.stops.filter(\.isWatched).count) vistos"])
                    .padding(.top, 12.u)
                if !chapter.cast.isEmpty {
                    SagaDisplayText("Presenta", 17, color: SagaColors.muted, spacing: 0.22)
                        .padding(.top, 24.u)
                    HStack(alignment: .top, spacing: 14.u) {
                        ForEach(Array(chapter.cast.enumerated()), id: \.offset) { _, pair in
                            face(pair.character, pair.stop)
                        }
                    }
                    .padding(.top, 15.u)
                }
            }
            .padding(.horizontal, 40.u)
            .padding(.top, 48.u)
        }
        .frame(width: Road.width.u, height: RoadPage.cardHeight(chapter).u)
        .clipShape(shape)
        .overlay(shape.stroke(SagaColors.line, lineWidth: 1.u))
        .onAppear {
            if !chapter.cast.isEmpty { catalog.requestFaces(for: chapter.cast.map { $0.stop.node }) }
        }
    }

    private func facts(_ items: [String]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, f in
                if i > 0 {
                    Rectangle().fill(Color(sagaRGB: accent)).frame(width: 6.u, height: 6.u).padding(.horizontal, 12.u)
                }
                SagaDisplayText(f, 20, color: SagaColors.soft, spacing: 0.1)
            }
        }
    }

    private func face(_ who: FranchiseCharacter, _ stop: FranchiseStop) -> some View {
        let met = stop.isWatched
        let url = who.image.map { SagaArt.tmdb($0, size: "w185") } ?? catalog.faces[catalog.faceKey(who.actor)].flatMap { $0.isEmpty ? nil : $0 }
        let initials = who.name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
        return VStack(spacing: 0) {
            ZStack {
                Circle().fill(SagaColors.ink3)
                SagaDisplayText(initials, 26, color: Color(sagaRGB: 0x7B7B76))
                if let url {
                    SagaImage(url: url, grey: !met, alignment: .top, length: 120)
                        .clipShape(Circle())
                }
            }
            .frame(width: 82.u, height: 82.u)
            .overlay(Circle().stroke(met ? Color(sagaRGB: accent) : Color.white.opacity(0.14), lineWidth: (met ? 3 : 2).u).padding(-(met ? 1.5 : 1).u))
            SagaDisplayText(who.name, 18, color: met ? SagaColors.text : SagaColors.muted, spacing: 0.04, line: 1, align: .center, maxLines: 2)
                .padding(.top, 9.u)
            SagaBodyText(stop.node.title, 14, align: .center)
                .padding(.top, 4.u)
        }
        .frame(width: 104.u)
    }
}

// MARK: - El camino

/// El tramo de camino de un capítulo. Solo se trazan las curvas cerca de la pantalla.
private struct SagaRoadPiece: View {
    let chapter: RoadChapter
    let more: Bool
    let accent: UInt32
    /// La parte visible, en unidades desde arriba del tramo.
    let from: CGFloat
    let to: CGFloat

    var body: some View {
        let count = chapter.stops.count
        let segments = Road.segments(Road.points(offset: chapter.offset, count: count, more: more))
        let lit = Road.lit(chapter.stops, segmentCount: segments.count)
        let near = segments.indices.filter { segments[$0].to.y > from - 400 && segments[$0].from.y < to + 400 }
        Canvas { ctx, _ in
            let k = SagaUnit.k
            var paths: [(Int, Path)] = []
            for i in near {
                let s = segments[i]
                var p = Path()
                p.move(to: CGPoint(x: s.from.x * k, y: s.from.y * k))
                p.addCurve(to: CGPoint(x: s.to.x * k, y: s.to.y * k), control1: CGPoint(x: s.c1.x * k, y: s.c1.y * k), control2: CGPoint(x: s.c2.x * k, y: s.c2.y * k))
                paths.append((i, p))
            }
            let layers: [(Color, CGFloat, [CGFloat], CGLineCap, Int)] = [
                (.black, 40, [], .round, Int.max),
                (Color(sagaRGB: 0x1D1D20), 31, [], .round, Int.max),
                (.white.opacity(0.35), 3, [14, 16], .butt, Int.max),
                (Color(sagaRGB: accent), 7, [], .round, lit),
            ]
            for (color, width, dash, cap, until) in layers where until > 0 {
                let style = StrokeStyle(lineWidth: width * k, lineCap: cap, dash: dash.map { $0 * k })
                for (i, p) in paths where i < until {
                    ctx.stroke(p, with: .color(color), style: style)
                }
            }
        }
        .frame(width: Road.width.u, height: Road.height(count: count, more: more).u)
        .allowsHitTesting(false)
    }
}

private struct SagaStopLabel: View {
    let stop: FranchiseStop
    let x: CGFloat
    let isNext: Bool
    let accent: UInt32

    var body: some View {
        // el nombre va del lado con más lugar, hacia el centro de la página
        let left = x > SagaPage.width / 2
        let edge = Road.tileW / 2 + 38
        let room = (left ? x - Road.left : Road.left + Road.width - x) - edge
        let bright = isNext || stop.status == .inProgress
        let locked = SagaSettings.showsLockedStops && stop.status == .notStarted && !isNext
        let align: TextAlignment = left ? .trailing : .leading
        VStack(alignment: left ? .trailing : .leading, spacing: 3.u) {
            SagaDisplayText(stop.node.title, 29, color: locked ? Color(sagaRGB: 0x8A8A86) : SagaColors.text, spacing: 0.01, line: 1.04, align: align, maxLines: 3)
            SagaDisplayText(
                ([String(stop.node.year), SagaText.part(stop.node), SagaText.progress(stop)].compactMap { $0 }).joined(separator: " · "),
                18, color: bright ? Color(sagaRGB: accent) : SagaColors.muted, spacing: 0.1, line: 1.25, align: align, maxLines: 3
            )
        }
        .frame(width: max(room, 10).u, height: Road.tileH.u, alignment: left ? .trailing : .leading)
        .offset(x: (left ? x - edge - room : x + edge).u)
    }
}

private struct SagaStopTile: View {
    let stop: FranchiseStop
    let index: Int
    let isNext: Bool
    let focused: Bool
    let accent: UInt32
    let here: Bool

    var body: some View {
        let n = stop.node
        let locked = SagaSettings.showsLockedStops && stop.status == .notStarted && !isNext
        let shape = RoundedRectangle(cornerRadius: 6.u, style: .continuous)
        let grow: CGFloat = (focused ? 1.12 : 1) * (isNext ? 1.08 : 1)
        ZStack {
            ZStack(alignment: .bottom) {
                Color(sagaRGB: 0x141416)
                SagaImage(url: SagaArt.url(n, kind: .poster), fallback: n.poster, grey: locked, length: 220)
                LinearGradient(stops: [.init(color: .clear, location: 0.6), .init(color: .black.opacity(0.6), location: 1)], startPoint: .top, endPoint: .bottom)
                if n.episodeFrom != nil, let label = n.partLabel {
                    episodeChip(label, crossover: n.isCrossover)
                }
                if stop.status == .inProgress {
                    ZStack(alignment: .leading) {
                        Color.black
                        Color(sagaRGB: accent).frame(width: Road.tileW.u * CGFloat(min(max(stop.fraction, 0.04), 1)))
                    }
                    .frame(height: 6.u)
                }
            }
            .frame(width: Road.tileW.u, height: Road.tileH.u)
            .clipShape(shape)
            border(locked: locked)
            if locked { SagaLock() }
        }
        .frame(width: Road.tileW.u, height: Road.tileH.u)
        .overlay(alignment: .topTrailing) {
            if stop.isWatched {
                ZStack {
                    Circle().fill(Color.white)
                    Circle().stroke(Color.black, lineWidth: 2.5.u)
                    SagaTick().stroke(Color.black, style: StrokeStyle(lineWidth: 3.4.u, lineCap: .round, lineJoin: .round))
                        .frame(width: 17.u, height: 17.u)
                }
                .frame(width: 32.u, height: 32.u)
                .offset(x: 14.u, y: -14.u)
            }
        }
        .overlay(alignment: .top) {
            if isNext {
                SagaDisplayText(stop.status == .inProgress ? "Continúa" : "A continuación", 17, color: SagaColors.on(accent), spacing: 0.16)
                    .frame(width: Road.tileW.u, height: 25.u)
                    .background(Color(sagaRGB: accent))
                    .offset(y: -25.u)
            }
        }
        .overlay(alignment: .bottom) {
            // el título desde cuya ficha se abrió el mapa: una cinta blanca debajo, con una flecha hacia la portada
            if here {
                VStack(spacing: 0) {
                    SagaUpTriangle().fill(Color.white).frame(width: 16.u, height: 8.u)
                    SagaDisplayText(n.tv ? "Esta serie" : "Esta película", 18, color: SagaColors.ink, spacing: 0.12)
                        .frame(width: Road.tileW.u, height: 30.u)
                        .background(RoundedRectangle(cornerRadius: 4.u).fill(Color.white))
                }
                .offset(y: 40.u)
            }
        }
        .sagaFocusRing(focused, radius: 6, gap: 6)
        .background(
            // una sombra suave sobre el camino
            ZStack {
                ForEach([3, 2, 1], id: \.self) { i in
                    let o = CGFloat(i * 5).u
                    RoundedRectangle(cornerRadius: o + 6.u).fill(Color.black.opacity(0.2))
                        .padding(-o)
                        .offset(y: 10.u)
                }
            }
        )
        .rotationEffect(.degrees(index % 2 == 0 ? -2.5 : 2.5))
        .scaleEffect(grow)
        .animation(.sagaRoad(0.28), value: grow)
    }

    private func border(locked: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6.u, style: .continuous)
        let (color, width): (Color, CGFloat) = {
            if here { return (.white, 4.5) }
            if stop.isWatched { return (.white, 3.5) }
            if isNext || stop.status == .inProgress { return (Color(sagaRGB: accent), 4) }
            return (.white.opacity(0.4), 1.7)
        }()
        return shape.stroke(color, style: StrokeStyle(lineWidth: width.u, dash: locked ? [6.u, 5.u] : []))
            .frame(width: Road.tileW.u, height: Road.tileH.u)
    }

    private func episodeChip(_ label: String, crossover: Bool) -> some View {
        let ink: Color = crossover ? SagaColors.ink : .white
        return VStack(spacing: 0) {
            if crossover { SagaDisplayText("Crossover", 20, color: ink, spacing: 0.06) }
            SagaDisplayText(label, 20, color: ink, spacing: 0.06)
        }
        .frame(width: Road.tileW.u, height: (crossover ? 52 : 32).u)
        .background(crossover ? Color.white : SagaColors.ink.opacity(0.9))
    }
}

private struct SagaUpTriangle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Donde termina el camino

private struct SagaFinaleCard: View {
    let finale: FranchiseFinale
    let out: Bool

    private static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_MX")
        f.dateFormat = "d 'de' MMMM 'de' yyyy"
        return f
    }()

    private static let isoFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6.u, style: .continuous)
        let dark = Color(sagaRGB: 0x07130D)
        let date = Self.isoFormat.date(from: finale.releaseDate)
        let long = finale.title.count > 24
        ZStack(alignment: .top) {
            dark
            if let backdrop = finale.backdrop {
                SagaImage(url: SagaArt.tmdb(backdrop, size: "w1280"), alignment: .top, length: 1280).opacity(0.78)
            }
            SagaDots.view
            LinearGradient(stops: [
                .init(color: dark.opacity(0.1), location: 0), .init(color: dark.opacity(0.35), location: 0.45), .init(color: dark.opacity(0.9), location: 1),
            ], startPoint: .top, endPoint: .bottom)
            VStack(spacing: 0) {
                SagaDisplayText(out ? "Ya se estrenó" : "Aquí termina el camino… por ahora", 18, color: SagaColors.doom, spacing: 0.26)
                SagaDisplayText(finale.title, long ? 80 : 124, line: 0.9, align: .center, maxLines: long ? 2 : 1)
                    .padding(.top, 8.u)
                if let date {
                    SagaDisplayText(when(date), 22, color: Color(sagaRGB: 0xC4C4C0), spacing: 0.1)
                        .padding(.top, 14.u)
                }
                if let who = finale.character {
                    if let image = who.image {
                        SagaImage(url: SagaArt.tmdb(image, size: "w300"), alignment: .top, length: 300)
                            .frame(width: 148.u, height: 148.u)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(SagaColors.doom.opacity(0.6), lineWidth: 3.u))
                            .padding(.top, 24.u)
                    }
                    SagaDisplayText(who.name, 30, color: SagaColors.doom).padding(.top, 10.u)
                    SagaBodyText(who.actor, 15)
                }
            }
            .padding(.horizontal, 18.u)
            .padding(.top, RoadPage.finaleTop(finale).u)
        }
        .frame(width: Road.width.u, height: RoadPage.finaleHeight(finale).u)
        .clipShape(shape)
        .overlay(shape.stroke(SagaColors.doom.opacity(0.3), lineWidth: 1.u))
    }

    private func when(_ date: Date) -> String {
        let today = Calendar.current.startOfDay(for: Date())
        let days = Int((date.timeIntervalSince(today) / 86_400).rounded())
        let at = (finale.streaming ? "En streaming el " : "En cines el ") + Self.dayFormat.string(from: date)
        guard days > 0 else { return at }
        return (days == 1 ? "Falta 1 día" : "Faltan \(days) días") + " · " + at
    }
}
