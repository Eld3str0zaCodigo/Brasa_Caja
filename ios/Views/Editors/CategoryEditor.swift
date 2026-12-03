import SwiftUI

@MainActor struct CategoryEditor: View {
    @ObservedObject var store: AppViewModel
    let category: Categoria?
    @State private var name: String
    @State private var visible: Bool
    @State private var error = ""
    @Environment(\.dismiss) private var dismiss
    init(store:AppViewModel,category:Categoria?) {
        self.store=store; self.category=category
        _name=State(initialValue:category?.name ?? ""); _visible=State(initialValue:category?.visible != 0)
    }
    var body: some View {
        EditorShell(store:store,title:category == nil ? "Crear categoría" : "Editar categoría",localError:error,save:submit) {
            LabeledField(label:"Nombre",value:$name)
            Panel { Toggle("Mostrar en caja",isOn:$visible) }
        }
    }
    private func submit() {
        let clean=name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count<=32 else { error="Escribe un nombre válido (máximo 32 caracteres)."; return }
        error=""
        var body:[String:Any]=["name":clean,"visible":visible]
        if let category { body["old"]=category.name }
        Task { if await store.mutate("category",body) { dismiss() } }
    }
}
@MainActor struct RemoveCategoryEditor: View {
    @ObservedObject var store: AppViewModel
    let category: Categoria
    @State private var retire = false
    @State private var destination = ""
    @State private var error = ""
    @Environment(\.dismiss) private var dismiss
    var affected:[Producto] { store.products.filter { $0.category == category.name } }
    var body: some View {
        EditorShell(store:store,title:"¿Eliminar \(category.name)?",localError:error,saveTitle:affected.isEmpty ? "Eliminar categoría" : retire ? "Retirar productos y eliminar" : "Mover y eliminar",save:submit) {
            Panel {
                VStack(alignment:.leading,spacing:12) {
                    if affected.isEmpty { Text("La categoría está vacía.") }
                    else {
                        Text(affected.map(\.name).joined(separator:", "))
                        Toggle("Retirar estos productos de la carta",isOn:$retire)
                        Text("Los pedidos y ventas se conservan.").font(.caption)
                        if !retire {
                            Picker("Mover productos a",selection:$destination) {
                                Text("Elige categoría").tag("")
                                ForEach(store.categories.filter { $0.name != category.name }) { c in Text(c.name).tag(c.name) }
                            }
                        }
                    }
                }
            }
        }
    }
    private func submit() {
        guard affected.isEmpty || retire || store.categories.contains(where:{$0.name==destination && $0.name != category.name}) else { error="Elige otra categoría o retira los productos."; return }
        var body:[String:Any]=["name":category.name,"products":affected.map(\.id).sorted()]
        if retire { body["retire_products"]=true } else if !destination.isEmpty { body["destination"]=destination }
        error=""
        Task { if await store.mutate("removeCategory",body) { dismiss() } }
    }
}
