import SwiftUI

enum Tab: String, CaseIterable, Identifiable {
    case caja = "Caja", cocina = "Cocina", admin = "Administración", ventas = "Ventas"
    var id: String { rawValue }
    var icon: String { switch self { case .caja: return "creditcard"; case .cocina: return "fork.knife"; case .admin: return "shippingbox"; case .ventas: return "receipt" } }
    var heading: String { switch self { case .cocina: return "Pedidos en cocina"; case .ventas: return "Resumen de ventas"; default: return rawValue } }
}
@MainActor struct WorkspaceView: View {
    @ObservedObject var store: AppViewModel
    let session: Sesion
    @State private var tab: Tab
    @State private var stage = "Activos"
    @State private var logoutConfirm = false
    @Environment(\.scenePhase) private var phase
    var allowed: [Tab] { session.role == "admin" ? [.admin,.ventas] : session.role == "caja" ? [.caja,.cocina] : [.cocina] }
    init(store: AppViewModel, session: Sesion) {
        self.store = store; self.session = session
        _tab = State(initialValue:session.role == "admin" ? .admin : session.role == "cocina" ? .cocina : .caja)
    }
    var body: some View {
        GeometryReader { g in
            let wide = g.size.width >= 830
            VStack(spacing:0) {
                HStack {
                    Image(systemName:"flame.fill").foregroundStyle(ember).font(.title2)
                    Text("Brasa Caja").font(.system(size:25,weight:.black)).tracking(-1)
                    Spacer()
                    if wide { Text(session.name).font(.subheadline) }
                    Button { Task { await store.reload() } } label: { Image(systemName:"arrow.clockwise").padding(8) }.accessibilityLabel("Actualizar")
                    Button { logoutConfirm = true } label: { Image(systemName:"rectangle.portrait.and.arrow.right").padding(8) }.accessibilityLabel("Cerrar sesión")
                }.padding(.horizontal,16).padding(.vertical,10)
                if !store.error.isEmpty {
                    HStack { Text(store.error).font(.subheadline); Spacer(); Button { Task { await store.reload() } } label: { Image(systemName:"arrow.clockwise") } }.padding(12).background(ember.opacity(0.12))
                }
                if !store.message.isEmpty {
                    HStack { Text(store.message).font(.subheadline); Spacer(); Button { store.message = "" } label: { Image(systemName:"xmark") } }.padding(10).background(leaf.opacity(0.13))
                }
                if store.busy { ProgressView().frame(maxWidth:.infinity).padding(4) }
                HStack(spacing:0) {
                    if wide && allowed.count > 1 {
                        VStack(alignment:.leading,spacing:8) {
                            ForEach(allowed) { destination in tabButton(destination, wide:true) }
                            Spacer()
                        }.frame(width:192).padding(8)
                        Divider()
                    }
                    VStack(spacing:0) {
                        if session.role == "caja", !store.cocina.readyOrders.isEmpty {
                            Button {
                                tab = .cocina; stage = "Listo"
                            } label: {
                                HStack { Image(systemName:"takeoutbag.and.cup.and.straw"); VStack(alignment:.leading) {
                                    Text("Listos para recojo (\(store.cocina.readyOrders.count))").bold()
                                    Text(store.cocina.readyOrders.map { "#\($0.id) · \($0.customer)" }.joined(separator:"   ")).font(.caption).lineLimit(2)
                                }; Spacer(); Image(systemName:"chevron.right") }.padding(12).foregroundStyle(ink).background(leaf.opacity(0.13))
                            }.buttonStyle(.plain)
                        }
                        if store.state == nil { Spacer(); ProgressView(); Spacer() }
                        else {
                            ZStack {
                                if allowed.contains(.caja) { CajaView(store:store).opacity(tab == .caja ? 1 : 0).allowsHitTesting(tab == .caja).accessibilityHidden(tab != .caja) }
                                if allowed.contains(.cocina) { CocinaView(store:store,role:session.role,stage:$stage).opacity(tab == .cocina ? 1 : 0).allowsHitTesting(tab == .cocina).accessibilityHidden(tab != .cocina) }
                                if allowed.contains(.admin) { AdminView(store:store).opacity(tab == .admin ? 1 : 0).allowsHitTesting(tab == .admin).accessibilityHidden(tab != .admin) }
                                if allowed.contains(.ventas) { VentasView(store:store).opacity(tab == .ventas ? 1 : 0).allowsHitTesting(tab == .ventas).accessibilityHidden(tab != .ventas) }
                            }
                        }
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                }
                if !wide && allowed.count > 1 {
                    Divider()
                    HStack { ForEach(allowed) { destination in tabButton(destination,wide:false) } }.padding(8)
                }
            }
        }.background(cream.ignoresSafeArea())
            .confirmationDialog("¿Cerrar sesión?",isPresented:$logoutConfirm,titleVisibility:.visible) {
                Button("Cerrar sesión",role:.destructive) { Task { await store.logout() } }
                Button("Cancelar",role:.cancel) {}
            }
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds:3_000_000_000)
                    if !Task.isCancelled && phase == .active { await store.reload() }
                }
            }
            .onChange(of:phase) { value in if value == .active { Task { await store.reload() } } }
    }
    private func tabButton(_ t: Tab,wide:Bool) -> some View {
        Button { tab = t } label: {
            Group {
                if wide { HStack { Image(systemName:t.icon); Text(t.rawValue); Spacer() } }
                else { VStack(spacing:4) { Image(systemName:t.icon).font(.title3); Text(t.rawValue).font(.caption) }.frame(maxWidth:.infinity) }
            }.padding(12).foregroundStyle(tab == t ? ember : ink)
                .background(tab == t ? ember.opacity(0.12) : Color.clear,in:RoundedRectangle(cornerRadius:14))
        }.buttonStyle(.plain)
    }
}
