import Foundation

struct Linea: Decodable, Identifiable {
    let id, qty, price: Int
    let label: String
}
struct Pedido: Decodable, Identifiable {
    let id, total: Int
    let customer, channel, status, note, created_at: String
    let delivered_at, cancelled_at: String?
    let lines: [Linea]
}
