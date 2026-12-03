import SwiftUI

@MainActor struct PersonalizarView: View {
    @ObservedObject var store: AppViewModel
    let product: Producto
    let add: (Comanda)->Void
    @Environment(\.dismiss) private var dismiss
    @State private var line: Comanda
    init(store:AppViewModel,product:Producto,slot:UUID,initial:Comanda? = nil,add:@escaping (Comanda)->Void) {
        self.store = store; self.product = product; self.add = add
        var l = initial ?? Comanda(product:product.id)
        l.slot = slot
        if initial == nil && product.form == "drink" { l.temperature = product.temperature == "Ambas" ? "Helada" : product.temperature }
        _line = State(initialValue:l)
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    GeometryReader { g in PhotoView(value:product.photo ?? "").frame(width:g.size.width,height:g.size.height).clipped() }.frame(height:200).clipShape(RoundedRectangle(cornerRadius:16))
                    Heading(product.name)
                    if product.form == "burger" {
                        Panel {
                            VStack(alignment:.leading,spacing:12) {
                                Text("Ingredientes incluidos").font(.headline)
                                ForEach(store.caja.recipe(product.id),id:\.ingredient_id) { r in
                                    Toggle(isOn:Binding(get:{ !line.removed.contains(r.ingredient_id) },set:{ if $0 { line.removed.remove(r.ingredient_id) } else { line.removed.insert(r.ingredient_id) } })) {
                                        VStack(alignment:.leading) {
                                            Text(store.ingredient(r.ingredient_id)?.name ?? "")
                                            Text("× \(r.qty) · Retirar − \(money((store.ingredient(r.ingredient_id)?.deduction ?? 0)*r.qty))").font(.caption)
                                        }
                                    }
                                }
                            }
                        }
                        ForEach(["Crema","Extra"],id:\.self) { kind in
                            let items = store.caja.options(product.id).filter { $0.kind == kind }
                            if !items.isEmpty {
                                Panel {
                                    VStack(alignment:.leading,spacing:12) {
                                        Text(kind == "Crema" ? "Cremas" : "Extras").font(.headline)
                                        ForEach(items) { o in
                                            if kind == "Crema" {
                                                Toggle(store.ingredient(o.id)?.name ?? "",isOn:Binding(get:{ (line.options[o.id] ?? 0) > 0 },set:{ line.options[o.id] = $0 ? 1 : 0 }))
                                            } else {
                                                Stepper("\(store.ingredient(o.id)?.name ?? "") · + \(money(o.price)) × \(line.options[o.id,default:0])",value:Binding(get:{ line.options[o.id,default:0] },set:{ line.options[o.id] = $0 }),in:0...99)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    } else if product.form == "drink" {
                        Panel {
                            VStack(alignment:.leading,spacing:10) {
                                Text(product.volume).font(.headline)
                                Chips(values:product.temperature == "Ambas" ? ["Helada","Sin helar"] : [product.temperature],selected:$line.temperature)
                            }
                        }
                    }
                    let shortages = store.caja.shortages(store.cart.filter { $0.slot != line.slot }+[line])
                    if !shortages.isEmpty {
                        Panel { VStack(alignment:.leading) { Text("Falta stock").bold().foregroundStyle(ember); ForEach(shortages,id:\.self) { Text($0) } } }
                    }
                    Button {
                        add(line); dismiss()
                    } label: { Text("Agregar unidad · \(money(store.caja.price(line)))").frame(maxWidth:.infinity) }
                        .buttonStyle(PrimaryButtonStyle()).disabled(!store.caja.valid(line) || !shortages.isEmpty)
                        .opacity(!store.caja.valid(line) || !shortages.isEmpty ? 0.5 : 1)
                }.padding(16).frame(maxWidth:600)
            }.background(cream).navigationTitle("Personalizar").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Volver") { dismiss() } } }
        }
    }
}
