import Foundation

struct CocinaViewModel {
    let orders: [Pedido]
    var readyOrders: [Pedido] { orders.filter { $0.status == "Listo" } }

    func filtered(stage: String) -> [Pedido] {
        orders.filter {
            stage == "Activos"
                ? ["Pendiente", "En preparación", "Listo"].contains($0.status)
                : $0.status == stage
        }
    }
}

extension AppViewModel {
    @discardableResult
    func changeOrderStatus(_ id: Int, to status: String) async -> Bool {
        await mutate("status", ["id": id, "status": status])
    }
}
