import Foundation
import Combine

@MainActor final class AppViewModel: ObservableObject {
    let api = APIService(raiz: URL(string: "https://brasa-caja.onrender.com")!)
    @Published var session: Sesion?
    @Published var state: Estado?
    @Published var busy = false
    @Published var error = ""
    @Published var message = ""
    @Published var cart: [Comanda] = []
    private var fetching = false
    private var revision = 0
    private var pending: [String:String] = [:]
    var products: [Producto] { state?.products ?? [] }
    var ingredients: [Insumo] { state?.ingredients ?? [] }
    var categories: [Categoria] { state?.categories ?? [] }
    var orders: [Pedido] { state?.orders ?? [] }
    var auth: AuthViewModel { AuthViewModel(api: api) }
    var caja: CajaViewModel { CajaViewModel(state: state, cart: cart) }
    var cocina: CocinaViewModel { CocinaViewModel(orders: orders) }
    var admin: AdminViewModel { AdminViewModel(state: state) }
    var ventas: VentasViewModel { VentasViewModel(orders: orders, today: state?.today) }

    func product(_ id: Int) -> Producto? { products.first { $0.id == id } }
    func ingredient(_ id: Int) -> Insumo? { ingredients.first { $0.id == id } }

    func invalidateRefresh() { revision += 1 }
    func clearSession() {
        session = nil
        state = nil
        cart = []
        pending = [:]
    }

    func reload() async {
        guard let s = session, !fetching, !busy else { return }
        fetching = true
        let generation = revision
        defer { fetching = false }
        do {
            let next: Estado = try await api.solicitar("state", token: s.token)
            guard session?.token == s.token, !busy, revision == generation else { return }
            let previousCaja = caja
            let old = Dictionary(uniqueKeysWithValues: cart.map { ($0.id, previousCaja.signature($0)) })
            state = next
            let updatedCaja = caja
            let count = cart.count
            cart.removeAll { !updatedCaja.valid($0) || old[$0.id] != updatedCaja.signature($0) }
            if cart.count != count { message = "Cambió la carta. Vuelve a seleccionar las unidades afectadas." }
            error = ""
        } catch { if session?.token == s.token && revision == generation { handle(error) } }
    }
    func handle(_ e: Error) {
        error = e.localizedDescription
        if (e as? ErrorAPI)?.codigo == 401 { clearSession() }
    }
    @discardableResult func mutate(_ action: String, _ payload: [String:Any]) async -> Bool {
        guard let s = session, !busy else { return false }
        busy = true
        revision += 1
        error = ""; message = ""
        defer { busy = false }
        do {
            let fingerprint = action + (try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])).base64EncodedString()
            var body = payload
            let key = pending[fingerprint] ?? UUID().uuidString.lowercased()
            pending[fingerprint] = key
            body["request_key"] = key
            let result: Mensaje = try await api.solicitar(action, token: s.token, datos: body)
            pending.removeValue(forKey: fingerprint)
            message = result.message
            do { let next: Estado = try await api.solicitar("state", token: s.token); state = next }
            catch { handle(error) }
            return true
        } catch { handle(error); return false }
    }
}
