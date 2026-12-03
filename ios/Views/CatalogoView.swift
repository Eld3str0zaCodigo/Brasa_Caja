import SwiftUI

@MainActor struct CatalogoView: View {
    @ObservedObject var store: AppViewModel
    let section: AdminSection
    @Binding var category: String
    @Binding var editor: Editor?
    private var controls: AdminControls { AdminControls(busy: store.busy, editor: $editor) }
    private var currentCategory: String { store.admin.selectedCategory(category) }

    @ViewBuilder var body: some View {
        switch section {
        case .carta:
            if store.categories.isEmpty { controls.create("Crear la primera categoría",.category(nil)) }
            else {
                Panel {
                    Picker("Categoría del producto",selection:Binding(get:{currentCategory},set:{category=$0})) {
                        ForEach(store.categories) { c in Text(c.name).tag(c.name) }
                    }.pickerStyle(.menu)
                }
                controls.create("Crear producto",.product(currentCategory,nil))
                ForEach(store.products.filter { $0.category == currentCategory }) { p in
                    Panel {
                        HStack {
                            Button { editor = .product(p.category,p) } label: {
                                HStack {
                                    PhotoView(value:p.photo ?? "").frame(width:64,height:64).clipped().clipShape(RoundedRectangle(cornerRadius:10))
                                    VStack(alignment:.leading,spacing:4) {
                                        Text(p.name).font(.headline)
                                        Text(money(p.price) + (p.volume.isEmpty ? "" : " · \(p.volume)")).font(.subheadline).foregroundStyle(.secondary)
                                    }; Spacer()
                                }
                            }.buttonStyle(.plain)
                            controls.trash("removeProduct",p.id,p.name,"Dejará de aparecer en caja. Se conservarán sus ventas, pedidos y existencias.")
                        }
                    }
                }
            }
        case .categorias:
            controls.create("Crear categoría",.category(nil))
            ForEach(store.categories) { c in
                Panel {
                    HStack {
                        controls.editRow(c.name,c.visible == 1 ? "Visible en caja" : "Oculta en caja",.category(c))
                        Button { editor = .removeCategory(c) } label: { Image(systemName:"trash") }.buttonStyle(.plain).foregroundStyle(ember).disabled(store.busy).accessibilityLabel("Eliminar \(c.name)")
                    }
                }
            }
        default: EmptyView()
        }
    }
}
