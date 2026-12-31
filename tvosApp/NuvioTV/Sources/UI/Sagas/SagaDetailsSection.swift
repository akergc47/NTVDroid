import SwiftUI

/// La portada «Saga - X» al final de la ficha: abre el mapa de su saga con este título marcado y resaltado.
struct SagaDetailsSection: View {
    let saga: SagaForDetails
    let entryLocked: Bool
    let onSelect: () -> Void
    let onFocus: () -> Void
    var onBack: (() -> Void)? = nil

    @ObservedObject private var catalog = SagaCatalog.shared
    @FocusState private var focused: Bool

    init(saga: SagaForDetails, entryLocked: Bool, onSelect: @escaping () -> Void, onFocus: @escaping () -> Void, onBack: (() -> Void)? = nil) {
        self.saga = saga
        self.entryLocked = entryLocked
        self.onSelect = onSelect
        self.onFocus = onFocus
        self.onBack = onBack
    }

    var body: some View {
        let cover = catalog.state.map { $0.cover(saga.pack) }
        VStack(alignment: .leading, spacing: 22) {
            Text("Saga")
                .font(.system(size: 34, weight: .semibold))
                .foregroundColor(.white.opacity(0.9))
            Button(action: onSelect) {
                HStack(alignment: .center, spacing: 28) {
                    SagaCoverArt(
                        pack: saga.pack,
                        line: cover?.progressLine ?? saga.count,
                        part: cover?.part ?? 0,
                        kicker: "Saga"
                    )
                    .frame(width: 200, height: 300)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(focused ? Color.white : Color.white.opacity(0.12), lineWidth: focused ? 5 : 1)
                    )
                    .shadow(color: .black.opacity(focused ? 0.55 : 0), radius: focused ? 16 : 0, y: focused ? 6 : 0)
                    .scaleEffect(focused ? 1.06 : 1)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Saga - \(saga.name)".uppercased())
                            .font(.custom(SagaFonts.displayName, size: 46))
                            .foregroundColor(.white)
                            .lineLimit(2)
                        Text([saga.count, saga.years].compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 24, weight: .medium))
                            .foregroundColor(.white.opacity(0.7))
                        if let cover, let next = cover.next {
                            Text(cover.watched > 0 ? "Lo que sigue: \(next.node.title)" : "Empieza con: \(next.node.title)")
                                .font(.system(size: 22))
                                .foregroundColor(Color(sagaRGB: saga.pack.accent))
                                .lineLimit(1)
                        }
                        Text("Abrir el mapa de la saga")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(focused ? .black : .white.opacity(0.85))
                            .padding(.horizontal, 18)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(focused ? Color.white : Color.white.opacity(0.12)))
                            .padding(.top, 6)
                    }
                    .frame(maxWidth: 640, alignment: .leading)
                }
                .padding(.vertical, 16)
                .padding(.horizontal, 12)
                .animation(.sagaRoad(0.28), value: focused)
            }
            .buttonStyle(SagaPlainCardButtonStyle())
            .focused($focused)
            .onChange(of: focused) { _, isFocused in
                if isFocused { onFocus() }
            }
        }
        .focusSection()
        .onExitCommand { onBack?() }
        .onAppear { SagaFonts.registerIfNeeded() }
    }
}

struct SagaPlainCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.85 : 1)
    }
}
