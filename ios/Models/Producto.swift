import Foundation

struct Producto: Decodable, Identifiable {
    let id, price: Int
    let name, category, form, volume, temperature: String
    let photo: String?
    let stock_id: Int?
}
