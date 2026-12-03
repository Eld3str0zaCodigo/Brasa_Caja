import SwiftUI

enum AdminSection: String, CaseIterable, Identifiable {
    case carta = "Carta", ingredientes = "Ingredientes", stock = "Stock general", extras = "Extras", cremas = "Cremas", categorias = "Categorías"
    var id: String { rawValue }
    var title: String { self == .carta ? "Productos de la carta" : self == .extras ? "Precios de extras" : rawValue }
    var icon: String {
        switch self { case .carta: return "fork.knife"; case .ingredientes: return "list.bullet"; case .stock: return "shippingbox"; case .extras: return "plus.circle"; case .cremas: return "drop"; case .categorias: return "square.grid.2x2" }
    }
    var subtitle: String {
        switch self { case .carta: return "Hamburguesas, bebidas y acompañamientos"; case .ingredientes: return "Armar recetas y elegir qué se ofrece como extra"; case .stock: return "Existencias, reposiciones y mínimos"; case .extras: return "Ajustar el recargo de los insumos en caja"; case .cremas: return "Elegir las salsas disponibles"; case .categorias: return "Organizar los filtros de caja" }
    }
}
enum Editor: Identifiable {
    case category(Categoria?), removeCategory(Categoria), product(String, Producto?), ingredient(Insumo?,String), stock, amount(Insumo,String), remove(String,Int,String,String)
    var id: String {
        switch self {
        case .category(let c): return "category-\(c?.name ?? "new")"
        case .removeCategory(let c): return "remove-\(c.name)"
        case .product(let c,let p): return "product-\(c)-\(p?.id ?? 0)"
        case .ingredient(let i,let k): return "ingredient-\(k)-\(i?.id ?? 0)"
        case .stock: return "stock-new"
        case .amount(let i,let a): return "\(a)-\(i.id)"
        case .remove(let a,let i,_,_): return "\(a)-\(i)"
        }
    }
}

@MainActor struct AdminView: View {
    @ObservedObject var store: AppViewModel
    @State private var section: AdminSection?
    @State private var category = ""
    @State private var editor: Editor?
    var low: [Insumo] { store.admin.lowStock }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:14) {
                if let section {
                    Button { self.section = nil } label: { Label("Administración",systemImage:"chevron.left") }.buttonStyle(.plain).foregroundStyle(ember)
                    Heading(section.title)
                    sectionContent(section)
                } else {
                    Heading("Administración")
                    if !low.isEmpty {
                        Panel {
                            DisclosureGroup {
                                ForEach(low) { i in
                                    HStack {
                                        VStack(alignment:.leading) {
                                            Text(i.name).bold()
                                            Text("Disponible: \(i.available) \(i.unit) · Mínimo: \(i.minimum)").font(.caption)
                                        }; Spacer()
                                        Button("Reponer") { editor = .amount(i,"restock") }.buttonStyle(OutlineButtonStyle()).disabled(store.busy)
                                    }.padding(.vertical,5)
                                }
                            } label: {
                                Label("Alertas de stock (\(low.count))",systemImage:"exclamationmark.triangle.fill").font(.headline).foregroundStyle(ember)
                            }
                        }
                    }
                    ForEach(AdminSection.allCases) { item in
                        Button { section = item } label: {
                            Panel {
                                HStack(spacing:14) {
                                    Image(systemName:item.icon).font(.title2).foregroundStyle(ember).frame(width:30)
                                    VStack(alignment:.leading,spacing:5) { Text(item.title).font(.headline); Text(item.subtitle).font(.subheadline).foregroundStyle(.secondary) }
                                    Spacer(); Image(systemName:"chevron.right").foregroundStyle(.secondary)
                                }
                            }
                        }.buttonStyle(.plain)
                    }
                }
            }.padding(16).frame(maxWidth:1000)
        }.refreshable { await store.reload() }
            .sheet(item:$editor) { item in
                switch item {
                case .category(let c): CategoryEditor(store:store,category:c)
                case .removeCategory(let c): RemoveCategoryEditor(store:store,category:c)
                case .product(let category,let p): ProductEditor(store:store,category:category,product:p)
                case .ingredient(let i,let kind): IngredientEditor(store:store,item:i,kind:kind)
                case .stock: StockEditor(store:store)
                case .amount(let i,let a): AmountEditor(store:store,item:i,action:a)
                case .remove(let a,let id,let title,let message): RemoveEditor(store:store,action:a,id:id,title:title,message:message)
                }
            }
    }
    @ViewBuilder private func sectionContent(_ section: AdminSection) -> some View {
        switch section {
        case .carta, .categorias:
            CatalogoView(store: store, section: section, category: $category, editor: $editor)
        case .ingredientes, .extras, .cremas:
            IngredientesView(store: store, section: section, editor: $editor)
        case .stock:
            InventarioView(store: store, editor: $editor)
        }
    }
}
