import Foundation

struct Insumo: Decodable, Identifiable {
    let id, stock, available, minimum, reserved, deduction, stock_only, packaged, burger_default: Int
    let name, unit: String
}

struct Receta: Decodable {
    let product_id, ingredient_id, qty: Int
}
struct Opcion: Decodable, Identifiable {
    var id: Int { ingredient_id }
    let ingredient_id, price, enabled: Int
    let kind: String
    let product_id: Int?
}
