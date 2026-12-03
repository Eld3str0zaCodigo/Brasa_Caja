import SwiftUI
import UIKit
import PhotosUI

private let ink = Color(red: 35.0/255, green: 40.0/255, blue: 32.0/255)
private let cream = Color(red: 248.0/255, green: 246.0/255, blue: 239.0/255)
private let ember = Color(red: 164.0/255, green: 60.0/255, blue: 27.0/255)
private let edge = Color(red: 225.0/255, green: 222.0/255, blue: 210.0/255)
private let leaf = Color(red: 0.19, green: 0.39, blue: 0.23)
private func money(_ n: Int) -> String { String(format: "S/ %.2f", Double(n)/100) }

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
struct Producto: Decodable, Identifiable {
    let id, price: Int
    let name, category, form, volume, temperature: String
    let photo: String?
    let stock_id: Int?
}
struct Insumo: Decodable, Identifiable {
    let id, stock, available, minimum, reserved, deduction, stock_only, packaged, burger_default: Int
    let name, unit: String
}
struct Categoria: Decodable, Identifiable {
    var id: String { name }
    let name, form: String
    let visible: Int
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
struct Estado: Decodable {
    let orders: [Pedido]
    let products: [Producto]
    let ingredients: [Insumo]
    let categories: [Categoria]
    let recipes: [Receta]
    let options, addons: [Opcion]
    let today: String
}
struct Sesion: Decodable { let token, name, role: String }
struct Mensaje: Decodable { let message: String }
struct Fallo: Decodable { let error: String }
struct ErrorAPI: LocalizedError {
    let mensaje: String
    var codigo: Int = 0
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
            throw ErrorAPI(mensaje: (try? JSONDecoder().decode(Fallo.self, from: data))?.error ?? "El servidor no respondió correctamente.", codigo: (response as? HTTPURLResponse)?.statusCode ?? 0)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

struct Comanda: Identifiable {
    let id = UUID()
    let product: Int
    var removed: Set<Int> = []
    var options: [Int:Int] = [:]
    var temperature = ""
    var qty = 1
}
@MainActor final class CajaStore: ObservableObject {
    let api = Cliente(raiz: URL(string: "https://brasa-caja.onrender.com")!)
    @Published var session: Sesion?
    @Published var state: Estado?
    @Published var busy = false
    @Published var error = ""
    @Published var message = ""
    @Published var cart: [Comanda] = []
    private var fetching = false
    private var pending: [String:String] = [:]
    var products: [Producto] { state?.products ?? [] }
    var ingredients: [Insumo] { state?.ingredients ?? [] }
    var categories: [Categoria] { state?.categories ?? [] }
    var orders: [Pedido] { state?.orders ?? [] }
    var visible: [Producto] { products.filter { p in categories.contains { $0.name == p.category && $0.visible == 1 } } }
    func product(_ id: Int) -> Producto? { products.first { $0.id == id } }
    func ingredient(_ id: Int) -> Insumo? { ingredients.first { $0.id == id } }
    func recipe(_ id: Int) -> [Receta] { (state?.recipes ?? []).filter { $0.product_id == id }.sorted { $0.ingredient_id < $1.ingredient_id } }
    func options(_ id: Int) -> [Opcion] { (state?.options ?? []).filter { $0.product_id == id }.sorted { $0.ingredient_id < $1.ingredient_id } }
    func price(_ line: Comanda) -> Int {
        guard let p = product(line.product) else { return 0 }
        let discount = recipe(p.id).filter { line.removed.contains($0.ingredient_id) }.reduce(0) { $0 + $1.qty * (ingredient($1.ingredient_id)?.deduction ?? 0) }
        return max(0, p.price - discount) + options(p.id).reduce(0) { $0 + $1.price * (line.options[$1.id] ?? 0) }
    }
    func label(_ line: Comanda) -> String {
        guard let p = product(line.product) else { return "Producto retirado" }
        var parts = recipe(p.id).map { r -> String in
            let name = ingredient(r.ingredient_id)?.name ?? ""
            return line.removed.contains(r.ingredient_id) ? "Sin \(name)" : "\(r.qty) × \(name)"
        }
        for o in options(p.id) {
            let n = line.options[o.id] ?? 0
            if n > 0 { parts.append("\(o.kind) · " + (n > 1 ? "\(n) × " : "") + (ingredient(o.id)?.name ?? "")) }
        }
        if !line.temperature.isEmpty { parts.append(line.temperature) }
        return p.name + " · " + parts.joined(separator: ", ")
    }
    var total: Int { cart.reduce(0) { $0 + price($1) * $1.qty } }
    func demand(_ lines: [Comanda]) -> [Int:Int] {
        var result: [Int:Int] = [:]
        for l in lines {
            for r in recipe(l.product) where !l.removed.contains(r.ingredient_id) {
                result[r.ingredient_id, default: 0] += r.qty * l.qty
            }
            for o in options(l.product) where o.kind != "Crema" {
                result[o.id, default: 0] += (l.options[o.id] ?? 0) * l.qty
            }
        }
        return result
    }
    func shortages(_ lines: [Comanda]) -> [String] {
        demand(lines).keys.sorted().compactMap { id in
            let required = demand(lines)[id] ?? 0
            guard let i = ingredient(id), required > i.available else { return nil }
            return "\(i.name): se necesitan \(required), quedan \(max(0,i.available))."
        }
    }
    func valid(_ line: Comanda) -> Bool {
        guard let p = product(line.product), visible.contains(where: { $0.id == p.id }) else { return false }
        if p.form == "drink" && !["Helada","Sin helar"].contains(line.temperature) { return false }
        return recipe(p.id).contains { !line.removed.contains($0.ingredient_id) } ||
            options(p.id).contains { $0.kind != "Crema" && (line.options[$0.id] ?? 0) > 0 }
    }
    func login(_ user: String, _ password: String, _ role: String) async {
        guard !busy else { return }
        error = ""
        guard !user.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !password.isEmpty else { error = "Ingresa tu usuario y contraseña."; return }
        busy = true
        defer { busy = false }
        do {
            let s: Sesion = try await api.solicitar("login", datos: ["user": user.trimmingCharacters(in: .whitespacesAndNewlines), "password": password])
            if s.role != role {
                let _: Mensaje = try await api.solicitar("logout", token: s.token, datos: [:])
                error = "Elige el área correspondiente a esta cuenta."
                return
            }
            let result: Estado = try await api.solicitar("state", token: s.token)
            state = result
            session = s
        } catch { self.error = error.localizedDescription }
    }
    func reload() async {
        guard let s = session, !fetching, !busy else { return }
        fetching = true
        defer { fetching = false }
        do {
            let old = Dictionary(uniqueKeysWithValues: cart.map { ($0.id, label($0) + "|" + String(price($0))) })
            let next: Estado = try await api.solicitar("state", token: s.token)
            guard session?.token == s.token, !busy else { return }
            state = next
            let count = cart.count
            cart.removeAll { !valid($0) || old[$0.id] != label($0) + "|" + String(price($0)) }
            if cart.count != count { message = "Cambió la carta. Vuelve a seleccionar las unidades afectadas." }
            error = ""
        } catch { handle(error) }
    }
    private func handle(_ e: Error) {
        error = e.localizedDescription
        if (e as? ErrorAPI)?.codigo == 401 { session = nil; state = nil; cart = []; pending = [:] }
    }
    @discardableResult func mutate(_ action: String, _ payload: [String:Any]) async -> Bool {
        guard let s = session, !busy else { return false }
        busy = true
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
    func send(customer: String, channel: String, note: String) async -> Bool {
        guard !customer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { error = "Escribe el nombre o número de mesa."; return false }
        guard !cart.isEmpty, cart.allSatisfy({ valid($0) }), shortages(cart).isEmpty else { error = "Revisa los productos y el stock."; return false }
        let items: [[String:Any]] = cart.map { l in
            ["id":l.product, "qty":l.qty, "temperature":l.temperature,
             "removed":l.removed.sorted(), "options":l.options.keys.sorted().compactMap { id -> [String:Int]? in
                 guard let n = l.options[id], n > 0 else { return nil }; return ["id":id,"qty":n]
             }, "label":label(l), "price":price(l)]
        }
        let ok = await mutate("order", ["customer":customer.trimmingCharacters(in: .whitespacesAndNewlines), "channel":channel, "note":note, "items":items])
        if ok { cart = [] }
        return ok
    }
    func logout() async {
        guard let s = session, !busy else { return }
        busy = true; defer { busy = false }
        do {
            let _: Mensaje = try await api.solicitar("logout", token: s.token, datos: [:])
            session = nil; state = nil; cart = []; pending = [:]; error = ""; message = ""
        } catch { handle(error) }
    }
}

private struct Panel<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        content.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(edge, lineWidth: 1))
    }
}
private struct Primary: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 15, weight: .semibold))
            .padding(.horizontal, 16).frame(minHeight: 46)
            .foregroundStyle(.white).background(ember.opacity(configuration.isPressed ? 0.75 : 1), in: RoundedRectangle(cornerRadius: 12))
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}
private struct Outline: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 14, weight: .semibold)).padding(12)
            .foregroundStyle(ink).background(cream, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(edge))
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}
private struct InputBox<Content: View>: View {
    let icon: String
    let content: Content
    init(_ icon: String, @ViewBuilder content: () -> Content) { self.icon = icon; self.content = content() }
    var body: some View {
        HStack { Image(systemName: icon).foregroundStyle(ink); content }
            .padding(14).background(.white, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(edge))
    }
}
private struct Photo: View {
    let value: String
    @ViewBuilder var body: some View {
        if value.hasPrefix("data:image/"), let comma = value.firstIndex(of: ","),
           let data = Data(base64Encoded: String(value[value.index(after: comma)...])),
           let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFill()
        } else if value.hasPrefix("https://"), let url = URL(string: value) {
            AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: { placeholder }
        } else if ["clasica","cheese","papas","limonada"].contains(value),
                  let path = Bundle.main.path(forResource: value, ofType: "jpg"),
                  let image = UIImage(contentsOfFile: path) {
            Image(uiImage: image).resizable().scaledToFill()
        } else { placeholder }
    }
    private var placeholder: some View {
        ZStack { cream; Image(systemName: "fork.knife").font(.largeTitle).foregroundStyle(ember) }
    }
}
private struct Area: Identifiable {
    let id, title, icon: String
    static let all = [Area(id:"caja",title:"Caja",icon:"creditcard"), Area(id:"cocina",title:"Cocina",icon:"fork.knife"), Area(id:"admin",title:"Administración",icon:"storefront")]
}
@main struct BrasaCajaApp: App {
    @StateObject private var store = CajaStore()
    var body: some Scene {
        WindowGroup {
            Group {
                if let s = store.session { Workspace(store:store, session:s).id(s.token) }
                else { Login(store:store) }
            }
            .preferredColorScheme(.light).tint(ember).foregroundStyle(ink)
        }
    }
}
private struct Login: View {
    @ObservedObject var store: CajaStore
    @State private var area = "caja"
    @State private var user = "caja"
    @State private var password = ""
    @State private var show = false
    var body: some View {
        GeometryReader { g in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ZStack(alignment: .bottomLeading) {
                        GeometryReader { p in
                            Photo(value:"clasica").frame(width:p.size.width,height:p.size.height).clipped()
                        }
                        LinearGradient(colors:[ink.opacity(0.96),ink.opacity(0.04)], startPoint:.leading,endPoint:.trailing)
                        VStack(alignment:.leading,spacing:3) {
                            Image(systemName:"flame.fill").font(.system(size:36)).foregroundStyle(Color(red:1,green:0.67,blue:0.44))
                            Text("Brasa Caja").font(.system(size:40,weight:.black)).tracking(-2).foregroundStyle(.white)
                            Text("Caja, cocina e inventario").font(.system(size:17)).foregroundStyle(.white)
                        }.padding(24)
                    }.frame(height:210).background(ink).clipShape(RoundedRectangle(cornerRadius:20))
                    Text("Iniciar sesión").font(.system(size:26,weight:.heavy)).padding(.top,8)
                    Text("Elige tu área de trabajo")
                    HStack(spacing:5) {
                        ForEach(Area.all) { a in
                            Button {
                                area = a.id; user = a.id; password = ""; store.error = ""
                            } label: {
                                VStack(spacing:6) {
                                    Image(systemName:a.icon).font(.system(size:22))
                                    Text(a.title).font(.system(size:12,weight:.bold)).lineLimit(1).minimumScaleFactor(0.75)
                                }.frame(maxWidth:.infinity).padding(.vertical,12)
                                    .foregroundStyle(area == a.id ? Color.white : ink)
                                    .background(area == a.id ? ink : Color.white,in:RoundedRectangle(cornerRadius:12))
                                    .overlay(RoundedRectangle(cornerRadius:12).stroke(edge))
                            }.buttonStyle(.plain)
                        }
                    }
                    InputBox("person") { TextField("Usuario",text:$user).textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled() }
                    InputBox("lock") {
                        Group {
                            if show { TextField("Contraseña",text:$password) }
                            else { SecureField("Contraseña",text:$password) }
                        }.textContentType(.password).textInputAutocapitalization(.never).autocorrectionDisabled().onSubmit { signIn() }
                        Button { show.toggle() } label: { Image(systemName:show ? "eye.slash" : "eye") }.buttonStyle(.plain).accessibilityLabel("Mostrar u ocultar contraseña")
                    }
                    if !store.error.isEmpty { Text(store.error).foregroundStyle(ember).font(.subheadline) }
                    Button { signIn() } label: {
                        HStack { if store.busy { ProgressView().tint(.white) }; Text(store.busy ? "Ingresando…" : "Ingresar a \(area == "admin" ? "administración" : area)") }.frame(maxWidth:.infinity)
                    }.buttonStyle(Primary())
                }.disabled(store.busy).frame(maxWidth:430).padding(20)
                    .frame(maxWidth:.infinity,minHeight:g.size.height)
            }
        }.background(cream.ignoresSafeArea())
    }
    private func signIn() { Task { await store.login(user,password,area); if store.session != nil { password = "" } } }
}

private enum Tab: String, CaseIterable, Identifiable {
    case caja = "Caja", cocina = "Cocina", admin = "Administración", ventas = "Ventas"
    var id: String { rawValue }
    var icon: String { switch self { case .caja: return "creditcard"; case .cocina: return "fork.knife"; case .admin: return "shippingbox"; case .ventas: return "receipt" } }
    var heading: String { switch self { case .cocina: return "Pedidos en cocina"; case .ventas: return "Resumen de ventas"; default: return rawValue } }
}
private struct Workspace: View {
    @ObservedObject var store: CajaStore
    let session: Sesion
    @State private var tab: Tab
    @State private var stage = "Activos"
    @State private var logoutConfirm = false
    @Environment(\.scenePhase) private var phase
    var allowed: [Tab] { session.role == "admin" ? [.admin,.ventas] : session.role == "caja" ? [.caja,.cocina] : [.cocina] }
    init(store: CajaStore, session: Sesion) {
        self.store = store; self.session = session
        _tab = State(initialValue:session.role == "admin" ? .admin : session.role == "cocina" ? .cocina : .caja)
    }
    var body: some View {
        GeometryReader { g in
            let wide = g.size.width >= 830
            VStack(spacing:0) {
                HStack {
                    Image(systemName:"flame.fill").foregroundStyle(ember).font(.title2)
                    Text("Brasa Caja").font(.system(size:25,weight:.black)).tracking(-1)
                    Spacer()
                    if wide { Text(session.name).font(.subheadline) }
                    Button { Task { await store.reload() } } label: { Image(systemName:"arrow.clockwise").padding(8) }.accessibilityLabel("Actualizar")
                    Button { logoutConfirm = true } label: { Image(systemName:"rectangle.portrait.and.arrow.right").padding(8) }.accessibilityLabel("Cerrar sesión")
                }.padding(.horizontal,16).padding(.vertical,10)
                if !store.error.isEmpty {
                    HStack { Text(store.error).font(.subheadline); Spacer(); Button { Task { await store.reload() } } label: { Image(systemName:"arrow.clockwise") } }.padding(12).background(ember.opacity(0.12))
                }
                if !store.message.isEmpty {
                    HStack { Text(store.message).font(.subheadline); Spacer(); Button { store.message = "" } label: { Image(systemName:"xmark") } }.padding(10).background(leaf.opacity(0.13))
                }
                if store.busy { ProgressView().frame(maxWidth:.infinity).padding(4) }
                HStack(spacing:0) {
                    if wide && allowed.count > 1 {
                        VStack(alignment:.leading,spacing:8) {
                            ForEach(allowed) { destination in tabButton(destination, wide:true) }
                            Spacer()
                        }.frame(width:192).padding(8)
                        Divider()
                    }
                    VStack(spacing:0) {
                        if session.role == "caja", store.orders.contains(where: { $0.status == "Listo" }) {
                            Button {
                                tab = .cocina; stage = "Listo"
                            } label: {
                                HStack { Image(systemName:"takeoutbag.and.cup.and.straw"); VStack(alignment:.leading) {
                                    Text("Listos para recojo (\(store.orders.filter { $0.status == "Listo" }.count))").bold()
                                    Text(store.orders.filter { $0.status == "Listo" }.map { "#\($0.id) · \($0.customer)" }.joined(separator:"   ")).font(.caption).lineLimit(2)
                                }; Spacer(); Image(systemName:"chevron.right") }.padding(12).foregroundStyle(ink).background(leaf.opacity(0.13))
                            }.buttonStyle(.plain)
                        }
                        if store.state == nil { Spacer(); ProgressView(); Spacer() }
                        else {
                            switch tab {
                            case .caja: Register(store:store)
                            case .cocina: Kitchen(store:store,role:session.role,stage:$stage)
                            case .admin: Administration(store:store)
                            case .ventas: Sales(store:store)
                            }
                        }
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                }
                if !wide && allowed.count > 1 {
                    Divider()
                    HStack { ForEach(allowed) { destination in tabButton(destination,wide:false) } }.padding(8)
                }
            }
        }.background(cream.ignoresSafeArea())
            .confirmationDialog("¿Cerrar sesión?",isPresented:$logoutConfirm,titleVisibility:.visible) {
                Button("Cerrar sesión",role:.destructive) { Task { await store.logout() } }
                Button("Cancelar",role:.cancel) {}
            }
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds:3_000_000_000)
                    if !Task.isCancelled && phase == .active { await store.reload() }
                }
            }
            .onChange(of:phase) { value in if value == .active { Task { await store.reload() } } }
    }
    private func tabButton(_ t: Tab,wide:Bool) -> some View {
        Button { tab = t } label: {
            Group {
                if wide { HStack { Image(systemName:t.icon); Text(t.rawValue); Spacer() } }
                else { VStack(spacing:4) { Image(systemName:t.icon).font(.title3); Text(t.rawValue).font(.caption) }.frame(maxWidth:.infinity) }
            }.padding(12).foregroundStyle(tab == t ? ember : ink)
                .background(tab == t ? ember.opacity(0.12) : Color.clear,in:RoundedRectangle(cornerRadius:14))
        }.buttonStyle(.plain)
    }
}
private struct Heading: View {
    let text: String
    init(_ text:String) { self.text = text }
    var body: some View { Text(text).font(.system(size:30,weight:.heavy)).tracking(-0.7).frame(maxWidth:.infinity,alignment:.leading) }
}
private struct Chips: View {
    let values: [String]
    @Binding var selected: String
    var body: some View {
        ScrollView(.horizontal,showsIndicators:false) {
            HStack(spacing:7) {
                ForEach(values,id:\.self) { value in
                    Button { selected = value } label: {
                        Text(value).font(.subheadline.weight(.semibold)).padding(.horizontal,13).padding(.vertical,9)
                            .foregroundStyle(selected == value ? .white : ink)
                            .background(selected == value ? ink : .white,in:Capsule())
                            .overlay(Capsule().stroke(edge,lineWidth:1))
                    }.buttonStyle(.plain)
                }
            }
        }
    }
}
private struct Register: View {
    @ObservedObject var store: CajaStore
    @State private var started = false
    @State private var category = "Todo"
    @State private var chosen: Producto?
    @State private var checkout = false
    @State private var counts: [String:Int] = [:]
    @State private var slots: [String] = []
    @State private var step = 0
    @State private var cancel = false
    var active: [Categoria] { store.categories.filter { c in c.visible == 1 && store.visible.contains { $0.category == c.name } } }
    var body: some View {
        VStack(spacing:0) {
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    Heading("Caja")
                    if !started && store.cart.isEmpty {
                        VStack(alignment:.leading,spacing:12) {
                            Image(systemName:"receipt").font(.system(size:34)).foregroundStyle(Color(red:1,green:0.68,blue:0.49))
                            Text("Tomar un pedido").font(.system(size:26,weight:.bold)).foregroundStyle(.white)
                            Text("Anota las cantidades y prepara cada unidad con las indicaciones del cliente.").foregroundStyle(.white.opacity(0.8))
                            Button { started = true; slots = []; counts = [:]; step = 0 } label: { Label("Nuevo pedido",systemImage:"plus") }.buttonStyle(Primary())
                        }.padding(24).frame(maxWidth:.infinity,alignment:.leading).background(ink,in:RoundedRectangle(cornerRadius:20))
                    } else if slots.isEmpty && store.cart.isEmpty {
                        Panel {
                            VStack(alignment:.leading,spacing:14) {
                                Text("Nuevo pedido").font(.title2.bold())
                                Text("Indica cuántas unidades te pidió el cliente.").font(.subheadline)
                                ForEach(active) { c in
                                    Stepper("\(c.name) · \(counts[c.name,default:0])",value:Binding(get:{ counts[c.name,default:0] },set:{ n in
                                        let other = counts.values.reduce(0,+) - counts[c.name,default:0]
                                        counts[c.name] = min(n,max(0,50-other))
                                    }),in:0...50)
                                    Divider()
                                }
                                Button {
                                    slots = active.flatMap { Array(repeating:$0.name,count:counts[$0.name,default:0]) }; step = 0
                                    category = slots.first ?? "Todo"
                                } label: { Text("Continuar").frame(maxWidth:.infinity) }.buttonStyle(Primary()).disabled(counts.values.reduce(0,+) == 0).opacity(counts.values.reduce(0,+) == 0 ? 0.5 : 1)
                                Button("Cancelar") { started = false }.buttonStyle(Outline())
                            }
                        }
                    } else {
                        if step < slots.count {
                            Panel {
                                VStack(alignment:.leading,spacing:6) {
                                    Text("Unidad \(step+1) de \(slots.count)").font(.headline)
                                    Text("Elige un producto de \(slots[step])").font(.subheadline)
                                    ProgressView(value:Double(step),total:Double(slots.count)).tint(ember)
                                }
                            }
                            LazyVGrid(columns:[GridItem(.adaptive(minimum:150),spacing:12)],spacing:12) {
                                ForEach(store.visible.filter { $0.category == slots[step] }) { p in
                                    Button { chosen = p } label: { ProductCard(p:p) }.buttonStyle(.plain)
                                }
                            }
                        }
                        if !store.cart.isEmpty {
                            Panel {
                                VStack(alignment:.leading,spacing:10) {
                                    Text("Tu comanda").font(.headline)
                                    ForEach(store.cart) { line in
                                        HStack(alignment:.top) {
                                            VStack(alignment:.leading,spacing:4) {
                                                Text(store.product(line.product)?.name ?? "Producto").bold()
                                                Text(store.label(line)).font(.caption)
                                                Text(money(store.price(line)*line.qty)).font(.subheadline).foregroundStyle(ember)
                                            }; Spacer()
                                            Button(role:.destructive) {
                                                if let index = store.cart.firstIndex(where: { $0.id == line.id }) {
                                                    store.cart.remove(at:index)
                                                    if index < slots.count { slots.remove(at:index); step = max(0,step-1) }
                                                    if slots.isEmpty { started = false }
                                                }
                                            } label: { Image(systemName:"trash") }.buttonStyle(.plain).foregroundStyle(ember)
                                        }
                                        Divider()
                                    }
                                }
                            }
                        }
                        Button("Cancelar pedido") { cancel = true }.buttonStyle(Outline())
                    }
                }.padding(16).frame(maxWidth:1000)
            }.refreshable { await store.reload() }
            if !store.cart.isEmpty {
                Button { checkout = true } label: {
                    Label("Ver comanda (\(store.cart.count))    ·    \(money(store.total))",systemImage:"bag").frame(maxWidth:.infinity)
                }.buttonStyle(Primary()).padding(12)
                    .disabled(step < slots.count || store.busy || store.cart.count != slots.count)
                    .opacity(step < slots.count || store.cart.count != slots.count ? 0.5 : 1)
            }
        }.sheet(item:$chosen) { product in Customize(store:store,product:product) { line in store.cart.append(line); step += 1 } }
            .sheet(isPresented:$checkout) {
                Checkout(store:store) { started = false; counts = [:]; slots = []; step = 0; checkout = false }
            }
            .confirmationDialog("¿Cancelar este pedido?",isPresented:$cancel,titleVisibility:.visible) {
                Button("Descartar comanda",role:.destructive) { store.cart = []; started = false; slots = []; counts = [:]; step = 0 }
                Button("Continuar pedido",role:.cancel) {}
            }
            .onChange(of:store.cart.count) { n in
                if n < step { step = n }
            }
    }
}
private struct ProductCard: View {
    let p: Producto
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            GeometryReader { g in Photo(value:p.photo ?? "").frame(width:g.size.width,height:g.size.height).clipped() }.frame(height:140)
            VStack(alignment:.leading,spacing:5) {
                Text(p.name).font(.headline).lineLimit(2)
                if !p.volume.isEmpty { Text(p.volume).font(.caption) }
                Text(money(p.price)).font(.subheadline.bold()).foregroundStyle(ember)
            }.padding(12).frame(maxWidth:.infinity,alignment:.leading)
        }.background(.white).clipShape(RoundedRectangle(cornerRadius:15))
            .overlay(RoundedRectangle(cornerRadius:15).stroke(edge))
    }
}
private struct Customize: View {
    @ObservedObject var store: CajaStore
    let product: Producto
    let add: (Comanda)->Void
    @Environment(\.dismiss) private var dismiss
    @State private var line: Comanda
    init(store:CajaStore,product:Producto,add:@escaping (Comanda)->Void) {
        self.store = store; self.product = product; self.add = add
        var l = Comanda(product:product.id)
        if product.form == "drink" && product.temperature != "Ambas" { l.temperature = product.temperature }
        _line = State(initialValue:l)
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    GeometryReader { g in Photo(value:product.photo ?? "").frame(width:g.size.width,height:g.size.height).clipped() }.frame(height:200).clipShape(RoundedRectangle(cornerRadius:16))
                    Heading(product.name)
                    if product.form == "burger" {
                        Panel {
                            VStack(alignment:.leading,spacing:12) {
                                Text("Ingredientes incluidos").font(.headline)
                                ForEach(store.recipe(product.id),id:\.ingredient_id) { r in
                                    Toggle(isOn:Binding(get:{ !line.removed.contains(r.ingredient_id) },set:{ if $0 { line.removed.remove(r.ingredient_id) } else { line.removed.insert(r.ingredient_id) } })) {
                                        VStack(alignment:.leading) {
                                            Text(store.ingredient(r.ingredient_id)?.name ?? "")
                                            Text("× \(r.qty) · Retirar − \(money((store.ingredient(r.ingredient_id)?.deduction ?? 0)*r.qty))").font(.caption)
                                        }
                                    }
                                }
                            }
                        }
                        ForEach(["Crema","Extra"],id:\.self) { kind in
                            let items = store.options(product.id).filter { $0.kind == kind }
                            if !items.isEmpty {
                                Panel {
                                    VStack(alignment:.leading,spacing:12) {
                                        Text(kind == "Crema" ? "Cremas" : "Extras").font(.headline)
                                        ForEach(items) { o in
                                            if kind == "Crema" {
                                                Toggle(store.ingredient(o.id)?.name ?? "",isOn:Binding(get:{ (line.options[o.id] ?? 0) > 0 },set:{ line.options[o.id] = $0 ? 1 : 0 }))
                                            } else {
                                                Stepper("\(store.ingredient(o.id)?.name ?? "") · + \(money(o.price)) × \(line.options[o.id,default:0])",value:Binding(get:{ line.options[o.id,default:0] },set:{ line.options[o.id] = $0 }),in:0...99)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    } else if product.form == "drink" {
                        Panel {
                            VStack(alignment:.leading,spacing:10) {
                                Text(product.volume).font(.headline)
                                Chips(values:product.temperature == "Ambas" ? ["Helada","Sin helar"] : [product.temperature],selected:$line.temperature)
                            }
                        }
                    }
                    let shortages = store.shortages(store.cart+[line])
                    if !shortages.isEmpty {
                        Panel { VStack(alignment:.leading) { Text("Falta stock").bold().foregroundStyle(ember); ForEach(shortages,id:\.self) { Text($0) } } }
                    }
                    Button {
                        add(line); dismiss()
                    } label: { Text("Agregar unidad · \(money(store.price(line)))").frame(maxWidth:.infinity) }
                        .buttonStyle(Primary()).disabled(!store.valid(line) || !shortages.isEmpty)
                        .opacity(!store.valid(line) || !shortages.isEmpty ? 0.5 : 1)
                }.padding(16).frame(maxWidth:600)
            }.background(cream).navigationTitle("Personalizar").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Volver") { dismiss() } } }
        }
    }
}
private struct Checkout: View {
    @ObservedObject var store: CajaStore
    let complete: ()->Void
    @Environment(\.dismiss) private var dismiss
    @State private var customer = ""
    @State private var channel = "Salón"
    @State private var note = ""
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    Heading("Ver comanda")
                    InputBox("person") { TextField("Cliente o mesa",text:$customer) }
                    Chips(values:["Salón","Para llevar"],selected:$channel)
                    InputBox("note.text") { TextField("Nota para cocina",text:$note,axis:.vertical).lineLimit(2...4) }
                    Panel {
                        VStack(alignment:.leading,spacing:10) {
                            ForEach(store.cart) { l in
                                HStack(alignment:.top) { Text("\(l.qty) × \(store.label(l))"); Spacer(); Text(money(store.price(l)*l.qty)).bold() }
                                Divider()
                            }
                            HStack { Text("Total").font(.title2.bold()); Spacer(); Text(money(store.total)).font(.title2.bold()).foregroundStyle(ember) }
                        }
                    }
                    if !store.error.isEmpty { Text(store.error).foregroundStyle(ember) }
                    Button {
                        Task { if await store.send(customer:customer,channel:channel,note:note) { complete(); dismiss() } }
                    } label: { HStack { if store.busy { ProgressView().tint(.white) }; Text("Enviar pedido a cocina") }.frame(maxWidth:.infinity) }
                        .buttonStyle(Primary()).disabled(store.busy || customer.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }.padding(16).frame(maxWidth:600)
            }.background(cream).navigationTitle("Confirmar pedido").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Volver") { dismiss() }.disabled(store.busy) } }
        }.interactiveDismissDisabled(store.busy)
    }
}
private struct Kitchen: View {
    @ObservedObject var store: CajaStore
    let role: String
    @Binding var stage: String
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:14) {
                Heading("Pedidos en cocina")
                Chips(values:["Activos","Pendiente","En preparación","Listo"],selected:$stage)
                let orders = store.orders.filter { stage == "Activos" ? ["Pendiente","En preparación","Listo"].contains($0.status) : $0.status == stage }
                if orders.isEmpty { Panel { Text("No hay pedidos en esta etapa.").foregroundStyle(.secondary) } }
                LazyVGrid(columns:[GridItem(.adaptive(minimum:300),spacing:12)],spacing:12) {
                    ForEach(orders) { order in Ticket(store:store,order:order,role:role,actions:true) }
                }
            }.padding(16).frame(maxWidth:1000)
        }.refreshable { await store.reload() }
    }
}
private struct Ticket: View {
    @ObservedObject var store: CajaStore
    let order: Pedido
    let role: String
    let actions: Bool
    @State private var cancel = false
    @State private var detail = false
    var body: some View {
        Panel {
            VStack(alignment:.leading,spacing:10) {
                HStack(alignment:.top) {
                    Text("Pedido #\(order.id)").font(.system(size:20,weight:.heavy))
                    Spacer()
                    Text(order.status).font(.caption.bold()).padding(8).foregroundStyle(.white).background(order.status == "Cancelado" ? ember : leaf,in:Capsule())
                }
                Text("\(order.customer) · \(order.channel) · \(order.created_at.dropFirst(11).prefix(5))").font(.subheadline)
                if actions { Button { detail = true } label: { Label("Abrir detalle",systemImage:"arrow.up.left.and.arrow.down.right").font(.subheadline.bold()) }.buttonStyle(.plain).foregroundStyle(ember) }
                Divider()
                ForEach(order.lines) { l in
                    HStack(alignment:.top) { Text("\(l.qty) × \(l.label)").font(.subheadline); Spacer(); Text(money(l.qty*l.price)).font(.caption) }
                }
                if !order.note.isEmpty { Text("Nota: \(order.note)").font(.subheadline.weight(.semibold)) }
                Text("Total  \(money(order.total))").bold()
                if actions {
                    if order.status == "Pendiente" && role != "caja" { action("Empezar preparación","En preparación") }
                    if order.status == "En preparación" && role != "caja" { action("Marcar listo","Listo") }
                    if order.status == "Listo" && role != "cocina" { action("Entregar","Entregado") }
                    if order.status == "Pendiente" && role != "cocina" { Button("Cancelar pedido") { cancel = true }.buttonStyle(Outline()).disabled(store.busy) }
                }
            }
        }.confirmationDialog("¿Cancelar pedido #\(order.id)?",isPresented:$cancel,titleVisibility:.visible) {
            Button("Cancelar pedido",role:.destructive) { Task { await store.mutate("status",["id":order.id,"status":"Cancelado"]) } }
            Button("Volver",role:.cancel) {}
        }.sheet(isPresented:$detail) {
            NavigationStack { ScrollView { Ticket(store:store,order:order,role:role,actions:false).padding() }.background(cream).navigationTitle("Detalle del pedido").toolbar { ToolbarItem(placement:.confirmationAction) { Button("Cerrar") { detail = false } } } }
        }
    }
    private func action(_ label:String,_ status:String) -> some View {
        Button { Task { await store.mutate("status",["id":order.id,"status":status]) } } label: { Text(label).frame(maxWidth:.infinity) }.buttonStyle(Primary()).disabled(store.busy)
    }
}
private struct Sales: View {
    @ObservedObject var store: CajaStore
    @State private var date = Date()
    private var formatter: DateFormatter {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.timeZone = TimeZone(identifier:"America/Lima"); return f
    }
    var body: some View {
        let day = formatter.string(from:date)
        let sold = store.orders.filter { $0.status == "Entregado" && ($0.delivered_at ?? "").hasPrefix(day) }
        let closed = store.orders.filter { $0.status == "Cancelado" && ($0.cancelled_at ?? "").hasPrefix(day) }
        ScrollView {
            VStack(alignment:.leading,spacing:14) {
                Heading("Resumen de ventas")
                Panel { DatePicker("Fecha",selection:$date,in:...Date(),displayedComponents:.date).environment(\.locale,Locale(identifier:"es_PE")) }
                VStack(alignment:.leading,spacing:7) {
                    Text("Ventas entregadas").foregroundStyle(.white.opacity(0.7))
                    Text(money(sold.reduce(0){$0+$1.total})).font(.system(size:34,weight:.black)).foregroundStyle(.white)
                    Text("\(sold.count) entregados   ·   \(closed.count) cancelados").foregroundStyle(.white)
                }.padding(20).frame(maxWidth:.infinity,alignment:.leading).background(ink,in:RoundedRectangle(cornerRadius:16))
                if sold.isEmpty && closed.isEmpty { Panel { Text("Aún no hay pedidos cerrados para esta fecha.") } }
                ForEach(sold+closed) { order in Ticket(store:store,order:order,role:"admin",actions:false) }
            }.padding(16).frame(maxWidth:1000)
        }.refreshable { await store.reload() }
            .onAppear { if let today = store.state?.today, let d = formatter.date(from:today) { date = d.addingTimeInterval(43200) } }
    }
}
