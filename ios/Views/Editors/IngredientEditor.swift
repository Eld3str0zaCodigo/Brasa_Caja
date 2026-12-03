import SwiftUI

@MainActor struct IngredientEditor: View {
    @ObservedObject var store:AppViewModel
    let item:Insumo?
    let kind:String
    @State private var name:String
    @State private var unit:String
    @State private var stock="0"
    @State private var discount:String
    @State private var fee:String
    @State private var newFee:String
    @State private var enabled:Bool
    @State private var asExtra:Bool
    @State private var allBurgers:Bool
    @State private var error=""
    @Environment(\.dismiss) private var dismiss
    init(store:AppViewModel,item:Insumo?,kind:String) {
        self.store=store;self.item=item;self.kind=kind
        let addon=item.flatMap { store.admin.addon($0.id) }
        _name=State(initialValue:item?.name ?? "")
        _unit=State(initialValue:item?.unit ?? "porciones")
        _discount=State(initialValue:String(format:"%.2f",Double(item?.deduction ?? 0)/100))
        _fee=State(initialValue:String(format:"%.2f",Double(addon?.price ?? 0)/100))
        _newFee=State(initialValue:addon == nil ? "" : String(format:"%.2f",Double(addon?.price ?? 0)/100))
        _enabled=State(initialValue:addon?.enabled != 0)
        _asExtra=State(initialValue:addon?.kind == "Extra" && addon?.enabled == 1)
        _allBurgers=State(initialValue:item?.burger_default == 1)
    }
    var body:some View {
        EditorShell(store:store,title:"\(item == nil ? "Crear" : "Editar") \(kind.lowercased())",localError:error,save:submit) {
            LabeledField(label:"Nombre",value:$name)
            if kind == "Crema" { Panel { Toggle("Disponible en hamburguesas",isOn:$enabled) } }
            else if kind == "Extra" { LabeledField(label:"Precio del extra",value:$fee,keyboard:.decimalPad) }
            else {
                LabeledField(label:"Unidad",value:$unit)
                LabeledField(label:"Descuento al retirar una unidad",value:$discount,keyboard:.decimalPad)
                Panel {
                    VStack(alignment:.leading,spacing:12) {
                        Toggle("Ofrecer como extra",isOn:$asExtra)
                        Toggle("Incluir en todas las hamburguesas",isOn:$allBurgers)
                        Text("Añade una unidad a las recetas actuales y la sugiere en las nuevas. Al desmarcar, las recetas actuales conservan el ingrediente.").font(.caption)
                    }
                }
                if asExtra { LabeledField(label:"Precio como extra (opcional)",value:$newFee,keyboard:.decimalPad) }
            }
            if item == nil && kind != "Crema" { LabeledField(label:"Stock inicial",value:$stock,keyboard:.numberPad) }
        }
    }
    private func submit() {
        guard !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,!unit.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
              let qty=amount(stock),let d=cents(discount) else { error="Revisa el nombre, unidad, descuento y stock.";return }
        var body:[String:Any]=["name":name,"unit":unit,"stock":qty,"deduction":kind == "Crema" ? 0 : d]
        if let item { body["id"]=item.id } else { body["minimum"]=0 }
        if kind == "Ingrediente" {
            body["as_extra"]=asExtra;body["all_burgers"]=allBurgers
            if asExtra && !newFee.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                guard let f=cents(newFee) else { error="Ingresa un precio válido para el extra.";return }
                body["fee"]=f
            }
        } else {
            guard let f=cents(fee) else { error="Ingresa un precio válido.";return }
            body["kind"]=kind;body["fee"]=kind == "Crema" ? 0 : f;body["enabled"]=enabled
        }
        error=""
        Task { if await store.mutate("ingredient",body) { dismiss() } }
    }
}
