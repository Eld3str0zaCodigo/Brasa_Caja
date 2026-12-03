import SwiftUI

@MainActor struct CocinaView: View {
    @ObservedObject var store: AppViewModel
    let role: String
    @Binding var stage: String
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:14) {
                Heading("Pedidos en cocina")
                Chips(values:["Activos","Pendiente","En preparación","Listo"],selected:$stage)
                let orders = store.cocina.filtered(stage: stage)
                if orders.isEmpty { Panel { Text("No hay pedidos en esta etapa.").foregroundStyle(.secondary) } }
                LazyVGrid(columns:[GridItem(.adaptive(minimum:300),spacing:12)],spacing:12) {
                    ForEach(orders) { order in OrderCard(store:store,order:order,role:role,actions:true) }
                }
            }.padding(16).frame(maxWidth:1000)
        }.refreshable { await store.reload() }
    }
}
