import SwiftUI

@MainActor struct AmountEditor: View {
    @ObservedObject var store:AppViewModel
    let item:Insumo
    let action:String
    @State private var value:String
    @State private var error=""
    @Environment(\.dismiss) private var dismiss
    init(store:AppViewModel,item:Insumo,action:String) {
        self.store=store; self.item=item; self.action=action
        _value=State(initialValue:action == "stockMinimum" ? String(item.minimum) : "1")
    }
    var body:some View {
        EditorShell(store:store,title:(action == "stockMinimum" ? "Stock mínimo" : action == "stockUse" ? "Registrar uso" : "Reponer")+" · "+item.name,localError:error,save:submit) {
            Panel { Text("Disponible: \(item.available) \(item.unit)") }
            LabeledField(label:action == "stockMinimum" ? "Mínimo" : "Cantidad",value:$value,keyboard:.numberPad)
        }
    }
    private func submit() {
        guard let n=amount(value,minimum:action == "stockMinimum" ? 0 : 1) else { error="Ingresa una cantidad válida."; return }
        error=""
        let field=action == "stockMinimum" ? "minimum" : "qty"
        Task { if await store.mutate(action,["id":item.id,field:n]) { dismiss() } }
    }
}
@MainActor struct StockEditor: View {
    @ObservedObject var store:AppViewModel
    @State private var name=""
    @State private var unit="unidades"
    @State private var stock="0"
    @State private var minimum="0"
    @State private var error=""
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        EditorShell(store:store,title:"Nuevo artículo de stock",localError:error,save:submit) {
            LabeledField(label:"Nombre",value:$name)
            LabeledField(label:"Unidad",value:$unit)
            LabeledField(label:"Stock inicial",value:$stock,keyboard:.numberPad)
            LabeledField(label:"Mínimo",value:$minimum,keyboard:.numberPad)
        }
    }
    private func submit() {
        guard !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,!unit.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
              let qty=amount(stock),let min=amount(minimum) else { error="Completa los campos. Usa cantidades entre 0 y 9999.";return }
        error=""
        Task { if await store.mutate("stockItem",["name":name,"unit":unit,"stock":qty,"minimum":min]) { dismiss() } }
    }
}
