import SwiftUI

@MainActor struct OrderCard: View {
    @ObservedObject var store: AppViewModel
    let order: Pedido
    let role: String
    let actions: Bool
    @State private var cancel = false
    @State private var detail = false
    var body: some View {
        Panel {
            VStack(alignment:.leading,spacing:10) {
                HStack(alignment:.top) {
                    Text("Pedido #\(order.id)").font(.system(size:20,weight:.heavy))
                    Spacer()
                    Text(order.status).font(.caption.bold()).padding(8).foregroundStyle(.white).background(order.status == "Cancelado" ? ember : leaf,in:Capsule())
                }
                Text("\(order.customer) · \(order.channel) · \(order.created_at.dropFirst(11).prefix(5))").font(.subheadline)
                if actions { Button { detail = true } label: { Label("Abrir detalle",systemImage:"arrow.up.left.and.arrow.down.right").font(.subheadline.bold()) }.buttonStyle(.plain).foregroundStyle(ember) }
                Divider()
                ForEach(order.lines) { l in
                    HStack(alignment:.top) { Text("\(l.qty) × \(l.label)").font(.subheadline); Spacer(); Text(money(l.qty*l.price)).font(.caption) }
                }
                if !order.note.isEmpty { Text("Nota: \(order.note)").font(.subheadline.weight(.semibold)) }
                Text("Total  \(money(order.total))").bold()
                if actions {
                    if order.status == "Pendiente" && role != "caja" { action("Empezar preparación","En preparación") }
                    if order.status == "En preparación" && role != "caja" { action("Marcar listo","Listo") }
                    if order.status == "Listo" && role != "cocina" { action("Entregar","Entregado") }
                    if order.status == "Pendiente" && role != "cocina" { Button("Cancelar pedido") { cancel = true }.buttonStyle(OutlineButtonStyle()).disabled(store.busy) }
                }
            }
        }.confirmationDialog("¿Cancelar pedido #\(order.id)?",isPresented:$cancel,titleVisibility:.visible) {
            Button("Cancelar pedido",role:.destructive) { Task { await store.changeOrderStatus(order.id, to: "Cancelado") } }
            Button("Volver",role:.cancel) {}
        }.sheet(isPresented:$detail) {
            NavigationStack { ScrollView { OrderCard(store:store,order:order,role:role,actions:false).padding() }.background(cream).navigationTitle("Detalle del pedido").toolbar { ToolbarItem(placement:.confirmationAction) { Button("Cerrar") { detail = false } } } }
        }
    }
    private func action(_ label:String,_ status:String) -> some View {
        Button { Task { await store.changeOrderStatus(order.id, to: status) } } label: { Text(label).frame(maxWidth:.infinity) }.buttonStyle(PrimaryButtonStyle()).disabled(store.busy)
    }
}
