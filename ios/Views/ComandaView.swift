import SwiftUI

@MainActor struct ComandaView: View {
    @ObservedObject var store: AppViewModel
    let complete: ()->Void
    @Environment(\.dismiss) private var dismiss
    @Binding var customer: String
    @Binding var channel: String
    @Binding var note: String
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    Heading("Ver comanda")
                    CustomTextField("person") { TextField("APIService o mesa",text:$customer) }
                    Chips(values:["Salón","Para llevar"],selected:$channel)
                    CustomTextField("note.text") { TextField("Nota para cocina",text:$note,axis:.vertical).lineLimit(2...4) }
                    Panel {
                        VStack(alignment:.leading,spacing:10) {
                            ForEach(store.cart) { l in
                                HStack(alignment:.top) { Text("\(l.qty) × \(store.caja.label(l))"); Spacer(); Text(money(store.caja.price(l)*l.qty)).bold() }
                                Divider()
                            }
                            HStack { Text("Total").font(.title2.bold()); Spacer(); Text(money(store.caja.total)).font(.title2.bold()).foregroundStyle(ember) }
                        }
                    }
                    if !store.error.isEmpty { Text(store.error).foregroundStyle(ember) }
                    Button {
                        Task { if await store.send(customer:customer,channel:channel,note:note) { complete(); dismiss() } }
                    } label: { HStack { if store.busy { ProgressView().tint(.white) }; Text("Enviar pedido a cocina") }.frame(maxWidth:.infinity) }
                        .buttonStyle(PrimaryButtonStyle()).disabled(store.busy || customer.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }.padding(16).frame(maxWidth:600)
            }.background(cream).navigationTitle("Confirmar pedido").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Volver") { dismiss() }.disabled(store.busy) } }
        }.interactiveDismissDisabled(store.busy)
    }
}
