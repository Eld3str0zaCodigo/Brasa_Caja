import Foundation

struct VentasViewModel {
    let orders: [Pedido]
    let today: String?

    struct Summary {
        let sold: [Pedido]
        let closed: [Pedido]
        var total: Int { sold.reduce(0) { $0 + $1.total } }
    }

    var formatter: DateFormatter {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "America/Lima")
        return f
    }

    var initialDate: Date? {
        guard let today, let date = formatter.date(from: today) else { return nil }
        return date.addingTimeInterval(43200)
    }

    func summary(for date: Date) -> Summary {
        let day = formatter.string(from: date)
        return Summary(
            sold: orders.filter { $0.status == "Entregado" && ($0.delivered_at ?? "").hasPrefix(day) },
            closed: orders.filter { $0.status == "Cancelado" && ($0.cancelled_at ?? "").hasPrefix(day) }
        )
    }
}
