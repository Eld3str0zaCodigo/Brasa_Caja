import SwiftUI

@MainActor struct VentasView: View {
    @ObservedObject var store: AppViewModel
    @State private var date = Date()
    var body: some View {
        let summary = store.ventas.summary(for: date)
        let sold = summary.sold
        let closed = summary.closed
        ScrollView {
            VStack(alignment:.leading,spacing:14) {
                Heading("Resumen de ventas")
                Panel { DatePicker("Fecha",selection:$date,in:...Date(),displayedComponents:.date).environment(\.locale,Locale(identifier:"es_PE")) }
                VStack(alignment:.leading,spacing:7) {
                    Text("Ventas entregadas").foregroundStyle(.white.opacity(0.7))
                    Text(money(summary.total)).font(.system(size:34,weight:.black)).foregroundStyle(.white)
                    Text("\(sold.count) entregados   ·   \(closed.count) cancelados").foregroundStyle(.white)
                }.padding(20).frame(maxWidth:.infinity,alignment:.leading).background(ink,in:RoundedRectangle(cornerRadius:16))
                if sold.isEmpty && closed.isEmpty { Panel { Text("Aún no hay pedidos cerrados para esta fecha.") } }
                ForEach(sold+closed) { order in OrderCard(store:store,order:order,role:"admin",actions:false) }
            }.padding(16).frame(maxWidth:1000)
        }.refreshable { await store.reload() }
            .onAppear { if let initialDate = store.ventas.initialDate { date = initialDate } }
    }
}
