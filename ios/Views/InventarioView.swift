import SwiftUI

@MainActor struct InventarioView: View {
    @ObservedObject var store: AppViewModel
    @Binding var editor: Editor?
    private var controls: AdminControls { AdminControls(busy: store.busy, editor: $editor) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            controls.create("Nuevo artículo de stock",.stock)
            ForEach(store.ingredients) { i in
                if store.admin.addon(i.id)?.kind == "Crema" {
                    Panel { controls.editRow(i.name,store.admin.addon(i.id)?.enabled == 1 ? "Crema disponible" : "Crema agotada",.ingredient(i,"Crema")) }
                } else {
                    Panel {
                        VStack(alignment:.leading,spacing:9) {
                            Text(i.name).font(.headline)
                            Text("\(i.available) \(i.unit) disponibles · \(i.reserved) reservadas").font(.subheadline)
                            Text("Stock físico: \(i.stock) · Mínimo: \(i.minimum)").font(.caption).foregroundStyle(.secondary)
                            if i.available <= i.minimum {
                                Text("Stock bajo").font(.caption.bold()).padding(7).foregroundStyle(.white).background(ember,in:Capsule())
                            }
                            HStack {
                                Button("Reponer") { editor = .amount(i,"restock") }.buttonStyle(OutlineButtonStyle())
                                Button("Ajustar mínimo") { editor = .amount(i,"stockMinimum") }.buttonStyle(OutlineButtonStyle())
                            }
                            if i.stock_only == 1 {
                                HStack {
                                    Button("Registrar uso") { editor = .amount(i,"stockUse") }.buttonStyle(OutlineButtonStyle())
                                    Button("Retirar artículo") { editor = .remove("removeStockItem",i.id,i.name,"Se conservará el historial y el saldo de \(i.stock) \(i.unit).") }.buttonStyle(OutlineButtonStyle())
                                }
                            }
                        }.disabled(store.busy)
                    }
                }
            }
        }
    }
}
