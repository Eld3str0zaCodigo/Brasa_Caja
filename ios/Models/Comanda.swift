import Foundation

struct Comanda: Identifiable {
    let id = UUID()
    let product: Int
    var slot: UUID? = nil
    var removed: Set<Int> = []
    var options: [Int:Int] = [:]
    var temperature = ""
    var qty = 1
}

struct DraftSlot: Identifiable {
    let id = UUID()
    let category: String
}
