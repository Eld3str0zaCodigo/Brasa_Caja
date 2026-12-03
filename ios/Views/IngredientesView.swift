import SwiftUI

@MainActor struct IngredientesView: View {
    @ObservedObject var store: AppViewModel
    let section: AdminSection
    @Binding var editor: Editor?
    private var controls: AdminControls { AdminControls(busy: store.busy, editor: $editor) }

    @ViewBuilder var body: some View {
        switch section {
        case .ingredientes:
            controls.create("Crear ingrediente",.ingredient(nil,"Ingrediente"))
            ForEach(store.admin.recipeIngredients) { i in
                Panel {
                    HStack {
                        controls.editRow(i.name,store.admin.addon(i.id)?.enabled == 1 ? "Receta y extra" : "Solo receta",.ingredient(i,"Ingrediente"))
                        controls.trash("removeIngredient",i.id,i.name,"Se retirará de las recetas y de extras cuando no tenga reservas ni sea indispensable.")
                    }
                }
            }
        case .extras,.cremas:
            let kind = section == .cremas ? "Crema" : "Extra"
            Text(kind == "Crema" ? "Disponibles para todas las hamburguesas" : "En Ingredientes, activa «Ofrecer como extra». Aquí puedes cambiar su precio.").font(.subheadline)
            if kind == "Crema" { controls.create("Crear crema",.ingredient(nil,kind)) }
            ForEach(store.admin.addons.filter { $0.kind == kind && (kind == "Crema" || $0.enabled == 1) }) { addon in
                if let i = store.ingredient(addon.id) {
                    Panel {
                        HStack {
                            controls.editRow(i.name,kind == "Crema" ? (addon.enabled == 1 ? "Disponible" : "Agotada") : money(addon.price),.ingredient(i,kind))
                            controls.trash(kind == "Crema" ? "removeIngredient" : "removeExtra",i.id,i.name,kind == "Crema" ? "Se retirará la crema de las opciones." : "Dejará de ofrecerse como extra. El ingrediente seguirá en recetas e inventario.")
                        }
                    }
                }
            }
        default: EmptyView()
        }
    }
}
