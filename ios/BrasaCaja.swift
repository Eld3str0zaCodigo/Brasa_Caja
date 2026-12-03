import SwiftUI
import WebKit

struct Linea: Decodable, Identifiable {
    let id: Int
    let label: String
    let qty: Int
}
struct Pedido: Decodable, Identifiable {
    let id: Int
    let customer, channel, status: String
    let total: Int
    let lines: [Linea]
}
struct Producto: Decodable, Identifiable {
    let id, price: Int
    let name, category: String
}
struct Insumo: Decodable, Identifiable {
    let id, stock: Int
    let name, unit: String
}
struct Categoria: Decodable { let name: String; let visible: Int }
struct Estado: Decodable {
    let orders: [Pedido]
    let products: [Producto]
    let ingredients: [Insumo]
    let categories: [Categoria]
}
struct Sesion: Decodable { let token, name, role: String }
struct Mensaje: Decodable { let message: String }
struct Fallo: Decodable { let error: String }
struct ErrorAPI: LocalizedError {
    let mensaje: String
    var errorDescription: String? { mensaje }
}
struct Cliente {
    let raiz: URL
    func solicitar<T: Decodable>(_ accion: String, token: String = "", datos: [String: Any]? = nil) async throws -> T {
        let api = raiz.appendingPathComponent("brasa_api/index.php")
        guard var partes = URLComponents(url: api, resolvingAgainstBaseURL: false) else { throw URLError(.badURL) }
        partes.queryItems = [URLQueryItem(name: "action", value: accion)]
        guard let url = partes.url else { throw URLError(.badURL) }
        var req = URLRequest(url: url, timeoutInterval: 45)
        if !token.isEmpty { req.setValue(token, forHTTPHeaderField: "X-Brasa-Token") }
        if let datos {
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: datos, options: [.sortedKeys])
        }
        let (data,response) = try await URLSession.shared.data(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw ErrorAPI(mensaje: (try? JSONDecoder().decode(Fallo.self, from: data))?.error ?? "El servidor no respondió correctamente.")
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}
struct PanelWeb: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> WKWebView {
        let web = WKWebView()
        web.load(URLRequest(url: url))
        return web
    }
    func updateUIView(_ web: WKWebView, context: Context) {}
}
@main struct BrasaCajaApp: App {
    var body: some Scene { WindowGroup { Principal() } }
}
struct Principal: View {
    @AppStorage("servidor") var servidor = "https://brasa-caja.onrender.com"
    @State private var usuario = ""
    @State private var clave = ""
    @State private var sesion: Sesion?
    @State private var pedidos: [Pedido] = []
    @State private var aviso = ""
    @State private var ocupado = false
    @State private var panel = false
    @State private var carta: [Producto] = []
    @State private var stock: [Insumo] = []
    @State private var carrito: [Int:Int] = [:]
    @State private var clienteMesa = ""
    @State private var canal = "Salón"
    @State private var nota = ""
    @State private var pendiente: (firma: String, clave: String)?
    @State private var unidades = 1
    private var cliente: Cliente? {
        guard let url = URL(string: servidor.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "https", url.host != nil, url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil, ["","/"].contains(url.path) else { return nil }
        return Cliente(raiz: url)
    }
    var body: some View {
        NavigationStack {
            List {
                if let sesion, let cliente {
                    Section(sesion.name) {
                        Button("Abrir caja, carta e inventario") { panel = true }
                        Button("Actualizar pedidos") { ejecutar { try await cargar(cliente, sesion) } }
                    }
                    if sesion.role != "cocina" {
                        DisclosureGroup("Nuevo pedido") {
                            TextField("Cliente o mesa", text: $clienteMesa)
                            Picker("Modalidad", selection: $canal) {
                                Text("Salón").tag("Salón")
                                Text("Para llevar").tag("Para llevar")
                            }
                            TextField("Nota para cocina", text: $nota)
                            ForEach(carta) { producto in
                                Stepper(value: Binding(get: { carrito[producto.id] ?? 0 },
                                    set: { carrito[producto.id] = $0 }), in: 0...99) {
                                    Text("\(carrito[producto.id] ?? 0) × \(producto.name)")
                                }
                            }
                            let suma = carta.reduce(0) { $0 + $1.price * (carrito[$1.id] ?? 0) }
                            Button(String(format: "Enviar pedido · S/ %.2f", Double(suma)/100)) {
                                ejecutar {
                                    let items = carta.compactMap { p -> [String:Int]? in
                                        guard let n = carrito[p.id], n > 0 else { return nil }
                                        return ["id": p.id, "qty": n]
                                    }
                                    try await mutar("order", ["customer": clienteMesa, "channel": canal, "note": nota, "items":items], cliente, sesion)
                                    carrito = [:]
                                    clienteMesa = ""
                                    nota = ""
                                    try await cargar(cliente, sesion)
                                }
                            }.disabled(clienteMesa.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !carrito.values.contains(where: { $0 > 0 }))
                        }
                    }
                    if sesion.role == "admin" {
                        DisclosureGroup("Reposición de inventario") {
                            Stepper("Cantidad: \(unidades)", value: $unidades, in: 1...9999)
                            ForEach(stock) { item in
                                Button("Reponer \(item.name) · stock \(item.stock) \(item.unit)") {
                                    ejecutar {
                                        try await mutar("restock", ["id":item.id,"qty":unidades], cliente, sesion)
                                        try await cargar(cliente, sesion)
                                    }
                                }
                            }
                        }
                    }
                    if pedidos.isEmpty { Text("No hay pedidos para mostrar.") }
                    ForEach(pedidos) { pedido in
                        Section("#\(pedido.id) · \(pedido.customer)") {
                            Text("\(pedido.status) · \(pedido.channel)")
                            ForEach(pedido.lines) { linea in Text("\(linea.qty) × \(linea.label)") }
                            Text(String(format: "S/ %.2f", Double(pedido.total)/100))
                            ForEach(destinos(pedido.status, sesion.role), id: \.self) { siguiente in
                                Button(siguiente) {
                                    ejecutar {
                                        let _: Mensaje = try await cliente.solicitar("status", token: sesion.token,
                                            datos: ["id":pedido.id,"status":siguiente,"request_key":UUID().uuidString.lowercased()])
                                        try await cargar(cliente, sesion)
                                    }
                                }
                            }
                        }
                    }
                    Button("Cerrar sesión") {
                        ejecutar {
                            let _: Mensaje = try await cliente.solicitar("logout", token: sesion.token, datos: [:])
                            self.sesion = nil
                            pedidos = []
                            carrito = [:]
                            clienteMesa = ""
                            nota = ""
                            pendiente = nil
                        }
                    }
                } else {
                    Section("Conexión") {
                        TextField("https://tu-servicio.onrender.com", text: $servidor)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                    Section("Ingresar") {
                        TextField("Usuario", text: $usuario).textInputAutocapitalization(.never).autocorrectionDisabled()
                        SecureField("Contraseña", text: $clave)
                        Button("Entrar") {
                            ejecutar {
                                guard let cliente else { throw ErrorAPI(mensaje: "Ingresa la dirección HTTPS del sitio.") }
                                let cuenta: Sesion = try await cliente.solicitar("login", datos: ["user":usuario,"password":clave])
                                clave = ""
                                sesion = cuenta
                                try await cargar(cliente, cuenta)
                            }
                        }
                    }
                }
                if !aviso.isEmpty { Text(aviso).foregroundStyle(.red) }
                if ocupado { ProgressView() }
            }
            .disabled(ocupado)
            .navigationTitle("Brasa Caja")
            .sheet(isPresented: $panel) {
                if let cliente { NavigationStack { PanelWeb(url: cliente.raiz).toolbar { Button("Volver") { panel = false } } } }
            }
        }
    }
    private func destinos(_ estado: String, _ rol: String) -> [String] {
        switch estado {
        case "Pendiente": return (rol == "cocina" ? [] : ["Cancelado"]) + (rol == "caja" ? [] : ["En preparación"])
        case "En preparación": return rol == "caja" ? [] : ["Listo"]
        case "Listo": return rol == "cocina" ? [] : ["Entregado"]
        default: return []
        }
    }
    @MainActor private func cargar(_ cliente: Cliente, _ cuenta: Sesion) async throws {
        let estado: Estado = try await cliente.solicitar("state", token: cuenta.token)
        pedidos = estado.orders
        let visibles = Set(estado.categories.filter { $0.visible == 1 }.map { $0.name })
        carta = estado.products.filter { visibles.contains($0.category) }
        stock = estado.ingredients
    }
    @MainActor private func mutar(_ accion: String, _ datos: [String:Any], _ cliente: Cliente, _ cuenta: Sesion) async throws {
        let firma = accion + (try JSONSerialization.data(withJSONObject: datos, options: [.sortedKeys])).base64EncodedString()
        if pendiente?.firma != firma { pendiente = (firma, UUID().uuidString.lowercased()) }
        var cuerpo = datos
        cuerpo["request_key"] = pendiente?.clave
        let _: Mensaje = try await cliente.solicitar(accion, token: cuenta.token, datos: cuerpo)
        pendiente = nil
    }
    private func ejecutar(_ accion: @escaping @MainActor () async throws -> Void) {
        guard !ocupado else { return }
        ocupado = true
        aviso = ""
        Task { @MainActor in
            defer { ocupado = false }
            do { try await accion() } catch { aviso = error.localizedDescription }
        }
    }
}
