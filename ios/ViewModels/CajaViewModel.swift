import Foundation

struct CajaViewModel {
    let state: Estado?
    let cart: [Comanda]
    var products: [Producto] { state?.products ?? [] }
    var ingredients: [Insumo] { state?.ingredients ?? [] }
    var categories: [Categoria] { state?.categories ?? [] }

    var visible: [Producto] { products.filter { p in categories.contains { $0.name == p.category && $0.visible == 1 } } }
    func product(_ id: Int) -> Producto? { products.first { $0.id == id } }
    func ingredient(_ id: Int) -> Insumo? { ingredients.first { $0.id == id } }
    func recipe(_ id: Int) -> [Receta] { (state?.recipes ?? []).filter { $0.product_id == id }.sorted { $0.ingredient_id < $1.ingredient_id } }
    func options(_ id: Int) -> [Opcion] { (state?.options ?? []).filter { $0.product_id == id }.sorted { $0.ingredient_id < $1.ingredient_id } }
    func price(_ line: Comanda) -> Int {
        guard let p = product(line.product) else { return 0 }
        let discount = recipe(p.id).filter { line.removed.contains($0.ingredient_id) }.reduce(0) { $0 + $1.qty * (ingredient($1.ingredient_id)?.deduction ?? 0) }
        return max(0, p.price - discount) + options(p.id).reduce(0) { $0 + $1.price * (line.options[$1.id] ?? 0) }
    }
    func label(_ line: Comanda) -> String {
        guard let p = product(line.product) else { return "Producto retirado" }
        var parts = recipe(p.id).map { r -> String in
            let name = ingredient(r.ingredient_id)?.name ?? ""
            return line.removed.contains(r.ingredient_id) ? "Sin \(name)" : "\(r.qty) × \(name)"
        }
        for o in options(p.id) {
            let n = line.options[o.id] ?? 0
            if n > 0 { parts.append("\(o.kind) · " + (n > 1 ? "\(n) × " : "") + (ingredient(o.id)?.name ?? "")) }
        }
        if !line.temperature.isEmpty { parts.append(line.temperature) }
        return p.name + " · " + parts.joined(separator: ", ")
    }
    func signature(_ line: Comanda) -> String {
        let components = demand([line]).sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }.joined(separator: ",")
        return (product(line.product)?.category ?? "") + "|" + label(line) + "|" + String(price(line)) + "|" + components
    }
    var total: Int { cart.reduce(0) { $0 + price($1) * $1.qty } }
    func demand(_ lines: [Comanda]) -> [Int:Int] {
        var result: [Int:Int] = [:]
        for l in lines {
            for r in recipe(l.product) where !l.removed.contains(r.ingredient_id) {
                result[r.ingredient_id, default: 0] += r.qty * l.qty
            }
            for o in options(l.product) where o.kind != "Crema" {
                result[o.id, default: 0] += (l.options[o.id] ?? 0) * l.qty
            }
        }
        return result
    }
    func shortages(_ lines: [Comanda]) -> [String] {
        let requiredByIngredient = demand(lines)
        return requiredByIngredient.keys.sorted().compactMap { id in
            let required = requiredByIngredient[id] ?? 0
            guard let i = ingredient(id), required > i.available else { return nil }
            return "\(i.name): se necesitan \(required), quedan \(max(0,i.available))."
        }
    }
    func valid(_ line: Comanda) -> Bool {
        guard let p = product(line.product), visible.contains(where: { $0.id == p.id }) else { return false }
        if p.form == "drink" && (!["Helada","Sin helar"].contains(line.temperature) || (p.temperature != "Ambas" && p.temperature != line.temperature)) { return false }
        if !line.removed.isSubset(of:Set(recipe(p.id).map(\.ingredient_id))) { return false }
        if !Set(line.options.filter { $0.value > 0 }.keys).isSubset(of:Set(options(p.id).map(\.id))) { return false }
        return recipe(p.id).contains { !line.removed.contains($0.ingredient_id) } ||
            options(p.id).contains { $0.kind != "Crema" && (line.options[$0.id] ?? 0) > 0 }
    }
}

extension AppViewModel {
    func send(customer: String, channel: String, note: String) async -> Bool {
        guard !customer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { error = "Escribe el nombre o número de mesa."; return false }
        guard !cart.isEmpty, cart.allSatisfy({ caja.valid($0) }), caja.shortages(cart).isEmpty else { error = "Revisa los productos y el stock."; return false }
        let items: [[String:Any]] = cart.map { l in
            ["id":l.product, "qty":l.qty, "temperature":l.temperature,
             "removed":l.removed.sorted(), "options":l.options.keys.sorted().compactMap { id -> [String:Int]? in
                 guard let n = l.options[id], n > 0 else { return nil }; return ["id":id,"qty":n]
             }, "label":caja.label(l), "price":caja.price(l)]
        }
        let ok = await mutate("order", ["customer":customer.trimmingCharacters(in: .whitespacesAndNewlines), "channel":channel, "note":note, "items":items])
        if ok { cart = [] }
        return ok
    }
}
