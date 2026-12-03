import SwiftUI

struct UnitSelection: Identifiable {
    let id = UUID()
    let slot: DraftSlot
    let product: Producto
    let existing: Comanda?
}
@MainActor struct CajaView: View {
    @ObservedObject var store: AppViewModel
    @State private var started = false
    @State private var paused = false
    @State private var chosen: UnitSelection?
    @State private var checkout = false
    @State private var counts: [String:Int] = [:]
    @State private var slots: [DraftSlot] = []
    @State private var expanded: UUID?
    @State private var cancel = false
    @State private var customer = ""
    @State private var channel = "Salón"
    @State private var note = ""
    var active: [Categoria] { store.categories.filter { c in c.visible == 1 && store.caja.visible.contains { $0.category == c.name } } }
    private var complete: Bool { !slots.isEmpty && slots.allSatisfy { slot in store.cart.contains { $0.slot == slot.id } } }
    var body: some View {
        VStack(spacing:0) {
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    Heading("Caja")
                    if paused {
                        Button { paused = false } label: { Label("Continuar pedido",systemImage:"square.and.pencil").frame(maxWidth:.infinity) }.buttonStyle(PrimaryButtonStyle())
                    } else if !started {
                        VStack(alignment:.leading,spacing:12) {
                            Image(systemName:"receipt").font(.system(size:34)).foregroundStyle(Color(red:1,green:0.68,blue:0.49))
                            Text("Tomar un pedido").font(.system(size:26,weight:.bold)).foregroundStyle(.white)
                            Text("Anota las cantidades y prepara cada unidad con las indicaciones del cliente.").foregroundStyle(.white.opacity(0.8))
                            Button { started = true; counts = [:] } label: { Label("Nuevo pedido",systemImage:"plus") }.buttonStyle(PrimaryButtonStyle())
                        }.padding(24).frame(maxWidth:.infinity,alignment:.leading).background(ink,in:RoundedRectangle(cornerRadius:20))
                    } else if slots.isEmpty {
                        Panel {
                            VStack(alignment:.leading,spacing:14) {
                                Text("Nuevo pedido").font(.title2.bold())
                                Text("Indica cuántas unidades te pidió el cliente.").font(.subheadline)
                                ForEach(active) { c in
                                    Stepper("\(c.name) · \(counts[c.name,default:0])",value:Binding(get:{ counts[c.name,default:0] },set:{ n in
                                        let other = counts.values.reduce(0,+) - counts[c.name,default:0]
                                        counts[c.name] = min(n,max(0,50-other))
                                    }),in:0...50)
                                    Divider()
                                }
                                Button {
                                    slots = active.flatMap { c in (0..<counts[c.name,default:0]).map { _ in DraftSlot(category:c.name) } }
                                    expanded=slots.first?.id
                                } label: { Text("Empezar pedido (\(counts.values.reduce(0,+)))").frame(maxWidth:.infinity) }.buttonStyle(PrimaryButtonStyle()).disabled(counts.values.reduce(0,+) == 0).opacity(counts.values.reduce(0,+) == 0 ? 0.5 : 1)
                                Button("Volver") { started = false }.buttonStyle(OutlineButtonStyle())
                            }
                        }
                    } else {
                        ForEach(slots) { slot in
                            let index = slots.firstIndex { $0.id == slot.id } ?? 0
                            slotPanel(slot,index:index)
                        }
                        HStack {
                            Button("Pausar pedido") { paused = true }.buttonStyle(OutlineButtonStyle())
                            Button("Descartar pedido") { cancel = true }.buttonStyle(OutlineButtonStyle())
                        }
                    }
                }.padding(16).frame(maxWidth:1000)
            }.refreshable { await store.reload() }
            if !paused && !slots.isEmpty {
                Button { checkout = true } label: {
                    Label("Ver comanda (\(store.cart.count))    ·    \(money(store.caja.total))",systemImage:"bag").frame(maxWidth:.infinity)
                }.buttonStyle(PrimaryButtonStyle()).padding(12).disabled(!complete || store.busy).opacity(complete ? 1 : 0.5)
            }
        }.sheet(item:$chosen) { selection in
            PersonalizarView(store:store,product:selection.product,slot:selection.slot.id,initial:selection.existing) { line in
                var l=line; l.slot=selection.slot.id
                store.cart.removeAll { $0.slot==selection.slot.id }
                store.cart.append(l)
                sortCart()
                expanded=slots.first { slot in !store.cart.contains { $0.slot == slot.id } }?.id
            }
        }.sheet(isPresented:$checkout) {
            ComandaView(store:store,complete:{ clear(); checkout=false },customer:$customer,channel:$channel,note:$note)
        }.confirmationDialog("¿Descartar este pedido?",isPresented:$cancel,titleVisibility:.visible) {
            Button("Descartar",role:.destructive) { clear() }
            Button("Volver",role:.cancel) {}
        }.onChange(of:active.map(\.name)) { names in
            let invalid=Set(slots.filter { !names.contains($0.category) }.map(\.id))
            if !invalid.isEmpty {
                slots.removeAll { invalid.contains($0.id) }
                store.cart.removeAll { $0.slot.map { invalid.contains($0) } ?? false }
                counts=counts.filter { names.contains($0.key) }
                expanded=slots.first { slot in !store.cart.contains { $0.slot==slot.id } }?.id
                store.message="Una categoría cambió. Revisa las unidades del pedido."
            }
        }
    }
    private func slotPanel(_ slot:DraftSlot,index:Int)->some View {
        let current=store.cart.first { $0.slot == slot.id }
        return Panel {
            VStack(alignment:.leading,spacing:10) {
                Button { expanded = expanded == slot.id ? nil : slot.id } label: {
                    HStack {
                        Text("\(index+1)").font(.headline).frame(width:36,height:36).foregroundStyle(.white).background(ink,in:Circle())
                        VStack(alignment:.leading,spacing:4) {
                            Text(current.flatMap { store.product($0.product)?.name } ?? slot.category).font(.headline)
                            if let current { Text(store.caja.label(current)+" · "+money(store.caja.price(current))).font(.caption).foregroundStyle(.secondary) }
                            else { Text("Por elegir").font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer(); Image(systemName:expanded == slot.id ? "chevron.up" : "square.and.pencil").foregroundStyle(ember)
                    }
                }.buttonStyle(.plain)
                if expanded==slot.id {
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:145),spacing:10)],spacing:10) {
                        ForEach(store.caja.visible.filter { $0.category==slot.category }) { p in
                            Button { chosen=UnitSelection(slot:slot,product:p,existing:current?.product==p.id ? current : nil) } label: { ProductCard(p:p) }.buttonStyle(.plain)
                        }
                    }
                    Button { remove(slot) } label: { Label("Quitar esta unidad",systemImage:"cart.badge.minus") }.buttonStyle(OutlineButtonStyle())
                }
            }
        }
    }
    private func sortCart() {
        let indices=Dictionary(uniqueKeysWithValues:slots.enumerated().map { ($0.element.id,$0.offset) })
        store.cart.sort { ($0.slot.flatMap { indices[$0] } ?? Int.max) < ($1.slot.flatMap { indices[$0] } ?? Int.max) }
    }
    private func remove(_ slot:DraftSlot) {
        slots.removeAll { $0.id==slot.id }; store.cart.removeAll { $0.slot==slot.id }
        counts[slot.category]=max(0,counts[slot.category,default:0]-1)
        expanded=slots.first { s in !store.cart.contains { $0.slot==s.id } }?.id
    }
    private func clear() {
        store.cart=[]; started=false; paused=false; slots=[]; counts=[:]; expanded=nil; customer=""; note=""; channel="Salón"
    }
}
