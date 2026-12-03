import Foundation

struct Estado: Decodable {
    let orders: [Pedido]
    let products: [Producto]
    let ingredients: [Insumo]
    let categories: [Categoria]
    let recipes: [Receta]
    let options, addons: [Opcion]
    let today: String
}
