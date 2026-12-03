import Foundation

struct Categoria: Decodable, Identifiable {
    var id: String { name }
    let name, form: String
    let visible: Int
}
