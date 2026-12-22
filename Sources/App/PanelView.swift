import ServiceManagement
import SwiftUI

extension SessionState {
    var label: String {
        switch self {
        case .permission: return "Pide permiso"
        case .question: return "Pregunta"
        case .error: return "Error"
        case .done: return "Terminó"
        case .working: return "En proceso"
        }
    }
    var color: Color {
        switch self {
        case .permission, .question: return .purple
        case .error: return .red
        case .done: return .orange      // mismos colores que la app de Claude
        case .working: return .blue
        }
    }
    var icon: String {
        switch self {
        case .permission: return "hand.raised.fill"
        case .question: return "questionmark.bubble.fill"
        case .error: return "exclamationmark.triangle.fill"
        case .done: return "checkmark.circle.fill"
        case .working: return "circle.dotted"
        }
    }
}

struct RootView: View {
    @ObservedObject var store: Store
    var body: some View {
        Group { if store.expanded { ListPanel(store: store) } else { Tab(store: store) } }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.regularMaterial)
            .clipShape(store.place.edge.shape)
            .overlay(store.place.edge.shape.strokeBorder(.primary.opacity(0.12)))
    }
}

struct Tab: View {
    @ObservedObject var store: Store
    var body: some View {
        let edge = store.place.edge
        let stack = edge.vertical ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
        stack {
            Grip(store: store, horizontal: !edge.vertical)
            Button(action: store.toggle) {
                stack {
                    if let first = store.pending.first { Badge(count: store.pending.count, color: first.state.color) }
                    if !store.working.isEmpty { Badge(count: store.working.count, color: SessionState.working.color) }
                    if store.pending.isEmpty && store.working.isEmpty {
                        Image(systemName: "checkmark").foregroundStyle(.secondary).frame(width: 24, height: 24)
                    }
                    Image(systemName: edge.arrow(outward: false)).font(.caption.bold()).foregroundStyle(.secondary)
                        .frame(width: 24, height: 16)
                }
                .padding(edge.vertical ? .bottom : .trailing, 5)
                .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
            }
            .buttonStyle(FeedbackStyle(radius: 0))   // llega hasta el borde: el panel recorta las esquinas
            .help("Abrir pendientes")
            .accessibilityLabel("Abrir panel, \(store.pending.count) te esperan, \(store.working.count) en proceso")
        }
        .padding(edge.vertical ? .top : .leading, 5)
    }
}

struct Badge: View {
    let count: Int, color: Color
    var body: some View {
        Text("\(count)").font(.callout.bold()).foregroundStyle(.white)
            .frame(width: 24, height: 24).background(color, in: Circle())
    }
}

struct GroupTitle: View {
    let text: String, count: Int, color: Color
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text("\(text) (\(count))").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            Spacer()
        }
    }
}

struct ListPanel: View {
    @ObservedObject var store: Store
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                Grip(store: store, horizontal: true)
                Text("Sesiones").font(.headline)
                Spacer()
                Button { store.muted.toggle() } label: {
                    IconLabel(name: store.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                }.help(store.muted ? "Activar la voz" : "Silenciar la voz")
                    .accessibilityLabel(store.muted ? "Activar la voz" : "Silenciar la voz")
                OptionsMenu(store: store)
                Button(action: store.toggle) { IconLabel(name: store.place.edge.arrow(outward: true)) }
                    .help("Achicar").accessibilityLabel("Achicar panel")
            }
            .buttonStyle(FeedbackStyle(shrink: 0.88))
            .foregroundStyle(.primary)

            if store.pending.isEmpty && store.working.isEmpty {
                Text("No tienes nada pendiente.").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        if !store.pending.isEmpty {
                            GroupTitle(text: "Te esperan", count: store.pending.count, color: store.pending[0].state.color)
                            ForEach(store.pending) { Row(item: $0, store: store) }
                        }
                        if !store.working.isEmpty {
                            GroupTitle(text: "En proceso", count: store.working.count, color: SessionState.working.color)
                            ForEach(store.working) { Row(item: $0, store: store) }
                        }
                    }
                }
            }
        }
        .padding(12)
    }
}

struct Row: View {
    let item: Item
    let store: Store
    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Button { store.open(item) } label: {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        if item.state == .working {
                            Spinner(color: .systemBlue).frame(width: 14, height: 14)
                        } else {
                            Image(systemName: item.state.icon).foregroundStyle(item.state.color)
                        }
                        Text(item.project).fontWeight(.semibold).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(Self.ago(item.since)).font(.caption).foregroundStyle(.secondary).fixedSize()
                    }
                    Text(item.title.isEmpty ? item.state.label : "\(item.state.label) · \(item.title)")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if !item.message.isEmpty {
                        Text(item.message).font(.callout).lineLimit(2).multilineTextAlignment(.leading)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(FeedbackStyle(tint: item.state.color, radius: 10)).help("Ir a esta sesión")
            if item.state.needsUser {
                Button { store.dismiss(item) } label: { IconLabel(name: "checkmark") }
                    .buttonStyle(FeedbackStyle(rest: 0.07, shrink: 0.88))
                    .padding([.top, .trailing], 8).padding(.leading, 4)
                    .help("Marcar como listo").accessibilityLabel("Marcar \(item.project) como listo")
            }
        }
        .background(item.state.color.opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .leading) {
            UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 10).fill(item.state.color).frame(width: 4)
        }
    }
    static func ago(_ t: Double) -> String {
        let m = Int(Date().timeIntervalSince1970 - t) / 60
        return m < 1 ? "ahora" : m < 60 ? "\(m) min" : m < 1440 ? "\(m / 60) h" : "\(m / 1440) d"
    }
}

struct OptionsMenu: View {
    @ObservedObject var store: Store
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    var body: some View {
        Menu {
            Toggle("Abrir al iniciar sesión", isOn: Binding(get: { atLogin }, set: { on in
                try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                atLogin = SMAppService.mainApp.status == .enabled
            }))
            Picker("Posición", selection: Binding(get: { store.place.edge }, set: { if let e = $0 { store.move(to: e) } })) {
                ForEach(Edge4.allCases, id: \.self) { Text($0.label).tag(Optional($0)) }
            }
            .disabled(store.locked)
            Toggle("Bloquear posición", isOn: $store.locked)
            Divider()
            Toggle("Mantener sesiones al abrirlas", isOn: $store.keepOpened)
            Divider()
            Button("Salir de Session Dock") { NSApp.terminate(nil) }
        } label: { Image(systemName: "gearshape") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .frame(width: 26, height: 24).modifier(Feedback())
            .accessibilityLabel("Opciones")
    }
}
