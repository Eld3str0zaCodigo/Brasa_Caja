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
    var slot: UUID? = nil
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
    private var revision = 0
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
    func signature(_ line: Comanda) -> String {
        let components = demand([line]).sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }.joined(separator: ",")
        return (product(line.product)?.category ?? "") + "|" + label(line) + "|" + String(price(line)) + "|" + components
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
        let requiredByIngredient = demand(lines)
        return requiredByIngredient.keys.sorted().compactMap { id in
            let required = requiredByIngredient[id] ?? 0
            guard let i = ingredient(id), required > i.available else { return nil }
            return "\(i.name): se necesitan \(required), quedan \(max(0,i.available))."
        }
    }
    func valid(_ line: Comanda) -> Bool {
        guard let p = product(line.product), visible.contains(where: { $0.id == p.id }) else { return false }
        if p.form == "drink" && (!["Helada","Sin helar"].contains(line.temperature) || (p.temperature != "Ambas" && p.temperature != line.temperature)) { return false }
        if !line.removed.isSubset(of:Set(recipe(p.id).map(\.ingredient_id))) { return false }
        if !Set(line.options.filter { $0.value > 0 }.keys).isSubset(of:Set(options(p.id).map(\.id))) { return false }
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
        let generation = revision
        defer { fetching = false }
        do {
            let old = Dictionary(uniqueKeysWithValues: cart.map { ($0.id, signature($0)) })
            let next: Estado = try await api.solicitar("state", token: s.token)
            guard session?.token == s.token, !busy, revision == generation else { return }
            state = next
            let count = cart.count
            cart.removeAll { !valid($0) || old[$0.id] != signature($0) }
            if cart.count != count { message = "Cambió la carta. Vuelve a seleccionar las unidades afectadas." }
            error = ""
        } catch { if session?.token == s.token && revision == generation { handle(error) } }
    }
    private func handle(_ e: Error) {
        error = e.localizedDescription
        if (e as? ErrorAPI)?.codigo == 401 { session = nil; state = nil; cart = []; pending = [:] }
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
        busy = true; revision += 1; defer { busy = false }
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
@main @MainActor struct BrasaCajaApp: App {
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
@MainActor private struct Login: View {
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
@MainActor private struct Workspace: View {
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
                            ZStack {
                                if allowed.contains(.caja) { Register(store:store).opacity(tab == .caja ? 1 : 0).allowsHitTesting(tab == .caja).accessibilityHidden(tab != .caja) }
                                if allowed.contains(.cocina) { Kitchen(store:store,role:session.role,stage:$stage).opacity(tab == .cocina ? 1 : 0).allowsHitTesting(tab == .cocina).accessibilityHidden(tab != .cocina) }
                                if allowed.contains(.admin) { Administration(store:store).opacity(tab == .admin ? 1 : 0).allowsHitTesting(tab == .admin).accessibilityHidden(tab != .admin) }
                                if allowed.contains(.ventas) { Sales(store:store).opacity(tab == .ventas ? 1 : 0).allowsHitTesting(tab == .ventas).accessibilityHidden(tab != .ventas) }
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
                            .foregroundStyle(selected == value ? Color.white : ink)
                            .background(selected == value ? ink : Color.white,in:Capsule())
                            .overlay(Capsule().stroke(edge,lineWidth:1))
                    }.buttonStyle(.plain)
                }
            }
        }
    }
}
private struct DraftSlot: Identifiable {
    let id = UUID()
    let category: String
}
private struct UnitSelection: Identifiable {
    let id = UUID()
    let slot: DraftSlot
    let product: Producto
    let existing: Comanda?
}
@MainActor private struct Register: View {
    @ObservedObject var store: CajaStore
    @State private var started = false
    @State private var paused = false
    @State private var chosen: UnitSelection?
    @State private var checkout = false
    @State private var counts: [String:Int] = [:]
    @State private var slots: [DraftSlot] = []
    @State private var expanded: UUID?
    @State private var cancel = false
    @State private var customer = ""
    @State private var channel = "Salón"
    @State private var note = ""
    var active: [Categoria] { store.categories.filter { c in c.visible == 1 && store.visible.contains { $0.category == c.name } } }
    private var complete: Bool { !slots.isEmpty && slots.allSatisfy { slot in store.cart.contains { $0.slot == slot.id } } }
    var body: some View {
        VStack(spacing:0) {
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    Heading("Caja")
                    if paused {
                        Button { paused = false } label: { Label("Continuar pedido",systemImage:"square.and.pencil").frame(maxWidth:.infinity) }.buttonStyle(Primary())
                    } else if !started {
                        VStack(alignment:.leading,spacing:12) {
                            Image(systemName:"receipt").font(.system(size:34)).foregroundStyle(Color(red:1,green:0.68,blue:0.49))
                            Text("Tomar un pedido").font(.system(size:26,weight:.bold)).foregroundStyle(.white)
                            Text("Anota las cantidades y prepara cada unidad con las indicaciones del cliente.").foregroundStyle(.white.opacity(0.8))
                            Button { started = true; counts = [:] } label: { Label("Nuevo pedido",systemImage:"plus") }.buttonStyle(Primary())
                        }.padding(24).frame(maxWidth:.infinity,alignment:.leading).background(ink,in:RoundedRectangle(cornerRadius:20))
                    } else if slots.isEmpty {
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
                                    slots = active.flatMap { c in (0..<counts[c.name,default:0]).map { _ in DraftSlot(category:c.name) } }
                                    expanded=slots.first?.id
                                } label: { Text("Empezar pedido (\(counts.values.reduce(0,+)))").frame(maxWidth:.infinity) }.buttonStyle(Primary()).disabled(counts.values.reduce(0,+) == 0).opacity(counts.values.reduce(0,+) == 0 ? 0.5 : 1)
                                Button("Volver") { started = false }.buttonStyle(Outline())
                            }
                        }
                    } else {
                        ForEach(slots) { slot in
                            let index = slots.firstIndex { $0.id == slot.id } ?? 0
                            slotPanel(slot,index:index)
                        }
                        HStack {
                            Button("Pausar pedido") { paused = true }.buttonStyle(Outline())
                            Button("Descartar pedido") { cancel = true }.buttonStyle(Outline())
                        }
                    }
                }.padding(16).frame(maxWidth:1000)
            }.refreshable { await store.reload() }
            if !paused && !slots.isEmpty {
                Button { checkout = true } label: {
                    Label("Ver comanda (\(store.cart.count))    ·    \(money(store.total))",systemImage:"bag").frame(maxWidth:.infinity)
                }.buttonStyle(Primary()).padding(12).disabled(!complete || store.busy).opacity(complete ? 1 : 0.5)
            }
        }.sheet(item:$chosen) { selection in
            Customize(store:store,product:selection.product,slot:selection.slot.id,initial:selection.existing) { line in
                var l=line; l.slot=selection.slot.id
                store.cart.removeAll { $0.slot==selection.slot.id }
                store.cart.append(l)
                sortCart()
                expanded=slots.first { slot in !store.cart.contains { $0.slot == slot.id } }?.id
            }
        }.sheet(isPresented:$checkout) {
            Checkout(store:store,complete:{ clear(); checkout=false },customer:$customer,channel:$channel,note:$note)
        }.confirmationDialog("¿Descartar este pedido?",isPresented:$cancel,titleVisibility:.visible) {
            Button("Descartar",role:.destructive) { clear() }
            Button("Volver",role:.cancel) {}
        }.onChange(of:active.map(\.name)) { names in
            let invalid=Set(slots.filter { !names.contains($0.category) }.map(\.id))
            if !invalid.isEmpty {
                slots.removeAll { invalid.contains($0.id) }
                store.cart.removeAll { $0.slot.map { invalid.contains($0) } ?? false }
                counts=counts.filter { names.contains($0.key) }
                expanded=slots.first { slot in !store.cart.contains { $0.slot==slot.id } }?.id
                store.message="Una categoría cambió. Revisa las unidades del pedido."
            }
        }
    }
    private func slotPanel(_ slot:DraftSlot,index:Int)->some View {
        let current=store.cart.first { $0.slot == slot.id }
        return Panel {
            VStack(alignment:.leading,spacing:10) {
                Button { expanded = expanded == slot.id ? nil : slot.id } label: {
                    HStack {
                        Text("\(index+1)").font(.headline).frame(width:36,height:36).foregroundStyle(.white).background(ink,in:Circle())
                        VStack(alignment:.leading,spacing:4) {
                            Text(current.flatMap { store.product($0.product)?.name } ?? slot.category).font(.headline)
                            if let current { Text(store.label(current)+" · "+money(store.price(current))).font(.caption).foregroundStyle(.secondary) }
                            else { Text("Por elegir").font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer(); Image(systemName:expanded == slot.id ? "chevron.up" : "square.and.pencil").foregroundStyle(ember)
                    }
                }.buttonStyle(.plain)
                if expanded==slot.id {
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:145),spacing:10)],spacing:10) {
                        ForEach(store.visible.filter { $0.category==slot.category }) { p in
                            Button { chosen=UnitSelection(slot:slot,product:p,existing:current?.product==p.id ? current : nil) } label: { ProductCard(p:p) }.buttonStyle(.plain)
                        }
                    }
                    Button { remove(slot) } label: { Label("Quitar esta unidad",systemImage:"cart.badge.minus") }.buttonStyle(Outline())
                }
            }
        }
    }
    private func sortCart() {
        let indices=Dictionary(uniqueKeysWithValues:slots.enumerated().map { ($0.element.id,$0.offset) })
        store.cart.sort { ($0.slot.flatMap { indices[$0] } ?? Int.max) < ($1.slot.flatMap { indices[$0] } ?? Int.max) }
    }
    private func remove(_ slot:DraftSlot) {
        slots.removeAll { $0.id==slot.id }; store.cart.removeAll { $0.slot==slot.id }
        counts[slot.category]=max(0,counts[slot.category,default:0]-1)
        expanded=slots.first { s in !store.cart.contains { $0.slot==s.id } }?.id
    }
    private func clear() {
        store.cart=[]; started=false; paused=false; slots=[]; counts=[:]; expanded=nil; customer=""; note=""; channel="Salón"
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
@MainActor private struct Customize: View {
    @ObservedObject var store: CajaStore
    let product: Producto
    let add: (Comanda)->Void
    @Environment(\.dismiss) private var dismiss
    @State private var line: Comanda
    init(store:CajaStore,product:Producto,slot:UUID,initial:Comanda? = nil,add:@escaping (Comanda)->Void) {
        self.store = store; self.product = product; self.add = add
        var l = initial ?? Comanda(product:product.id)
        l.slot = slot
        if initial == nil && product.form == "drink" { l.temperature = product.temperature == "Ambas" ? "Helada" : product.temperature }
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
                    let shortages = store.shortages(store.cart.filter { $0.slot != line.slot }+[line])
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
@MainActor private struct Checkout: View {
    @ObservedObject var store: CajaStore
    let complete: ()->Void
    @Environment(\.dismiss) private var dismiss
    @Binding var customer: String
    @Binding var channel: String
    @Binding var note: String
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
@MainActor private struct Kitchen: View {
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
@MainActor private struct Ticket: View {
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
@MainActor private struct Sales: View {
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

private enum AdminSection: String, CaseIterable, Identifiable {
    case carta = "Carta", ingredientes = "Ingredientes", stock = "Stock general", extras = "Extras", cremas = "Cremas", categorias = "Categorías"
    var id: String { rawValue }
    var title: String { self == .carta ? "Productos de la carta" : self == .extras ? "Precios de extras" : rawValue }
    var icon: String {
        switch self { case .carta: return "fork.knife"; case .ingredientes: return "list.bullet"; case .stock: return "shippingbox"; case .extras: return "plus.circle"; case .cremas: return "drop"; case .categorias: return "square.grid.2x2" }
    }
    var subtitle: String {
        switch self { case .carta: return "Hamburguesas, bebidas y acompañamientos"; case .ingredientes: return "Armar recetas y elegir qué se ofrece como extra"; case .stock: return "Existencias, reposiciones y mínimos"; case .extras: return "Ajustar el recargo de los insumos en caja"; case .cremas: return "Elegir las salsas disponibles"; case .categorias: return "Organizar los filtros de caja" }
    }
}
private enum Editor: Identifiable {
    case category(Categoria?), removeCategory(Categoria), product(String, Producto?), ingredient(Insumo?,String), stock, amount(Insumo,String), remove(String,Int,String,String)
    var id: String {
        switch self {
        case .category(let c): return "category-\(c?.name ?? "new")"
        case .removeCategory(let c): return "remove-\(c.name)"
        case .product(let c,let p): return "product-\(c)-\(p?.id ?? 0)"
        case .ingredient(let i,let k): return "ingredient-\(k)-\(i?.id ?? 0)"
        case .stock: return "stock-new"
        case .amount(let i,let a): return "\(a)-\(i.id)"
        case .remove(let a,let i,_,_): return "\(a)-\(i)"
        }
    }
}
private extension CajaStore {
    var addons: [Opcion] { state?.addons ?? [] }
    func addon(_ id: Int) -> Opcion? { addons.first { $0.id == id } }
    var recipeIngredients: [Insumo] { ingredients.filter { $0.stock_only == 0 && $0.packaged == 0 && addon($0.id)?.kind != "Crema" } }
}
@MainActor private struct Administration: View {
    @ObservedObject var store: CajaStore
    @State private var section: AdminSection?
    @State private var category = ""
    @State private var editor: Editor?
    var currentCategory: String { store.categories.contains { $0.name == category } ? category : (store.categories.first { $0.form == "burger" }?.name ?? store.categories.first?.name ?? "") }
    var low: [Insumo] { store.ingredients.filter { store.addon($0.id)?.kind != "Crema" && $0.available <= $0.minimum }.sorted { $0.available < $1.available } }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:14) {
                if let section {
                    Button { self.section = nil } label: { Label("Administración",systemImage:"chevron.left") }.buttonStyle(.plain).foregroundStyle(ember)
                    Heading(section.title)
                    sectionContent(section)
                } else {
                    Heading("Administración")
                    if !low.isEmpty {
                        Panel {
                            DisclosureGroup {
                                ForEach(low) { i in
                                    HStack {
                                        VStack(alignment:.leading) {
                                            Text(i.name).bold()
                                            Text("Disponible: \(i.available) \(i.unit) · Mínimo: \(i.minimum)").font(.caption)
                                        }; Spacer()
                                        Button("Reponer") { editor = .amount(i,"restock") }.buttonStyle(Outline()).disabled(store.busy)
                                    }.padding(.vertical,5)
                                }
                            } label: {
                                Label("Alertas de stock (\(low.count))",systemImage:"exclamationmark.triangle.fill").font(.headline).foregroundStyle(ember)
                            }
                        }
                    }
                    ForEach(AdminSection.allCases) { item in
                        Button { section = item } label: {
                            Panel {
                                HStack(spacing:14) {
                                    Image(systemName:item.icon).font(.title2).foregroundStyle(ember).frame(width:30)
                                    VStack(alignment:.leading,spacing:5) { Text(item.title).font(.headline); Text(item.subtitle).font(.subheadline).foregroundStyle(.secondary) }
                                    Spacer(); Image(systemName:"chevron.right").foregroundStyle(.secondary)
                                }
                            }
                        }.buttonStyle(.plain)
                    }
                }
            }.padding(16).frame(maxWidth:1000)
        }.refreshable { await store.reload() }
            .sheet(item:$editor) { item in
                switch item {
                case .category(let c): CategoryEditor(store:store,category:c)
                case .removeCategory(let c): RemoveCategoryEditor(store:store,category:c)
                case .product(let category,let p): ProductEditor(store:store,category:category,product:p)
                case .ingredient(let i,let kind): IngredientEditor(store:store,item:i,kind:kind)
                case .stock: StockEditor(store:store)
                case .amount(let i,let a): AmountEditor(store:store,item:i,action:a)
                case .remove(let a,let id,let title,let message): RemoveEditor(store:store,action:a,id:id,title:title,message:message)
                }
            }
    }
    @ViewBuilder private func sectionContent(_ section: AdminSection) -> some View {
        switch section {
        case .carta:
            if store.categories.isEmpty { create("Crear la primera categoría",.category(nil)) }
            else {
                Panel {
                    Picker("Categoría del producto",selection:Binding(get:{currentCategory},set:{category=$0})) {
                        ForEach(store.categories) { c in Text(c.name).tag(c.name) }
                    }.pickerStyle(.menu)
                }
                create("Crear producto",.product(currentCategory,nil))
                ForEach(store.products.filter { $0.category == currentCategory }) { p in
                    Panel {
                        HStack {
                            Button { editor = .product(p.category,p) } label: {
                                HStack {
                                    Photo(value:p.photo ?? "").frame(width:64,height:64).clipped().clipShape(RoundedRectangle(cornerRadius:10))
                                    VStack(alignment:.leading,spacing:4) {
                                        Text(p.name).font(.headline)
                                        Text(money(p.price) + (p.volume.isEmpty ? "" : " · \(p.volume)")).font(.subheadline).foregroundStyle(.secondary)
                                    }; Spacer()
                                }
                            }.buttonStyle(.plain)
                            trash("removeProduct",p.id,p.name,"Dejará de aparecer en caja. Se conservarán sus ventas, pedidos y existencias.")
                        }
                    }
                }
            }
        case .ingredientes:
            create("Crear ingrediente",.ingredient(nil,"Ingrediente"))
            ForEach(store.recipeIngredients) { i in
                Panel {
                    HStack {
                        editRow(i.name,store.addon(i.id)?.enabled == 1 ? "Receta y extra" : "Solo receta",.ingredient(i,"Ingrediente"))
                        trash("removeIngredient",i.id,i.name,"Se retirará de las recetas y de extras cuando no tenga reservas ni sea indispensable.")
                    }
                }
            }
        case .extras,.cremas:
            let kind = section == .cremas ? "Crema" : "Extra"
            Text(kind == "Crema" ? "Disponibles para todas las hamburguesas" : "En Ingredientes, activa «Ofrecer como extra». Aquí puedes cambiar su precio.").font(.subheadline)
            if kind == "Crema" { create("Crear crema",.ingredient(nil,kind)) }
            ForEach(store.addons.filter { $0.kind == kind && (kind == "Crema" || $0.enabled == 1) }) { addon in
                if let i = store.ingredient(addon.id) {
                    Panel {
                        HStack {
                            editRow(i.name,kind == "Crema" ? (addon.enabled == 1 ? "Disponible" : "Agotada") : money(addon.price),.ingredient(i,kind))
                            trash(kind == "Crema" ? "removeIngredient" : "removeExtra",i.id,i.name,kind == "Crema" ? "Se retirará la crema de las opciones." : "Dejará de ofrecerse como extra. El ingrediente seguirá en recetas e inventario.")
                        }
                    }
                }
            }
        case .categorias:
            create("Crear categoría",.category(nil))
            ForEach(store.categories) { c in
                Panel {
                    HStack {
                        editRow(c.name,c.visible == 1 ? "Visible en caja" : "Oculta en caja",.category(c))
                        Button { editor = .removeCategory(c) } label: { Image(systemName:"trash") }.buttonStyle(.plain).foregroundStyle(ember).disabled(store.busy).accessibilityLabel("Eliminar \(c.name)")
                    }
                }
            }
        case .stock:
            create("Nuevo artículo de stock",.stock)
            ForEach(store.ingredients) { i in
                if store.addon(i.id)?.kind == "Crema" {
                    Panel { editRow(i.name,store.addon(i.id)?.enabled == 1 ? "Crema disponible" : "Crema agotada",.ingredient(i,"Crema")) }
                } else {
                    Panel {
                        VStack(alignment:.leading,spacing:9) {
                            Text(i.name).font(.headline)
                            Text("\(i.available) \(i.unit) disponibles · \(i.reserved) reservadas").font(.subheadline)
                            Text("Stock físico: \(i.stock) · Mínimo: \(i.minimum)").font(.caption).foregroundStyle(.secondary)
                            if i.available <= i.minimum {
                                Text("Stock bajo").font(.caption.bold()).padding(7).foregroundStyle(.white).background(ember,in:Capsule())
                            }
                            HStack {
                                Button("Reponer") { editor = .amount(i,"restock") }.buttonStyle(Outline())
                                Button("Ajustar mínimo") { editor = .amount(i,"stockMinimum") }.buttonStyle(Outline())
                            }
                            if i.stock_only == 1 {
                                HStack {
                                    Button("Registrar uso") { editor = .amount(i,"stockUse") }.buttonStyle(Outline())
                                    Button("Retirar artículo") { editor = .remove("removeStockItem",i.id,i.name,"Se conservará el historial y el saldo de \(i.stock) \(i.unit).") }.buttonStyle(Outline())
                                }
                            }
                        }.disabled(store.busy)
                    }
                }
            }
        }
    }
    private func create(_ text:String,_ item:Editor) -> some View {
        Button { editor = item } label: { Label(text,systemImage:"plus").frame(maxWidth:.infinity) }.buttonStyle(Primary()).disabled(store.busy)
    }
    private func editRow(_ title:String,_ subtitle:String,_ item:Editor) -> some View {
        Button { editor = item } label: {
            HStack {
                VStack(alignment:.leading,spacing:5) { Text(title).font(.headline); Text(subtitle).font(.subheadline).foregroundStyle(.secondary) }
                Spacer(); Image(systemName:"square.and.pencil").foregroundStyle(ember)
            }
        }.buttonStyle(.plain).disabled(store.busy)
    }
    private func trash(_ action:String,_ id:Int,_ name:String,_ detail:String) -> some View {
        Button { editor = .remove(action,id,name,detail) } label: { Image(systemName:"trash").padding(7) }.buttonStyle(.plain).foregroundStyle(ember).disabled(store.busy).accessibilityLabel("Retirar \(name)")
    }
}
@MainActor private struct EditorShell<Content:View>: View {
    @ObservedObject var store: CajaStore
    let title: String
    let localError: String
    let saveTitle: String
    let save: ()->Void
    let content: Content
    @Environment(\.dismiss) private var dismiss
    init(store:CajaStore,title:String,localError:String="",saveTitle:String="Guardar",save:@escaping ()->Void,@ViewBuilder content:()->Content) {
        self.store = store; self.title = title; self.localError = localError; self.saveTitle = saveTitle; self.save = save; self.content = content()
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    Heading(title)
                    content
                    if !localError.isEmpty || !store.error.isEmpty { Text(localError.isEmpty ? store.error : localError).font(.subheadline).foregroundStyle(ember) }
                    Button(action:save) {
                        HStack { if store.busy { ProgressView().tint(.white) }; Text(saveTitle) }.frame(maxWidth:.infinity)
                    }.buttonStyle(Primary()).disabled(store.busy)
                }.padding(16).frame(maxWidth:600)
            }.background(cream).navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Cancelar") { dismiss() }.disabled(store.busy) } }
        }.interactiveDismissDisabled(store.busy)
    }
}
private struct LabeledField: View {
    let label: String
    @Binding var value: String
    var keyboard: UIKeyboardType = .default
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            Text(label).font(.subheadline.weight(.semibold))
            TextField(label,text:$value).keyboardType(keyboard).padding(13)
                .background(.white,in:RoundedRectangle(cornerRadius:9))
                .overlay(RoundedRectangle(cornerRadius:9).stroke(edge))
        }
    }
}
private func cents(_ text:String) -> Int? {
    let cleaned = text.trimmingCharacters(in:.whitespacesAndNewlines).replacingOccurrences(of:",",with:".")
    guard cleaned.range(of:"^[0-9]{1,5}(\\.[0-9]{1,2})?$",options:.regularExpression) != nil,
          let n = Double(cleaned), n.isFinite, n >= 0, n <= 10000 else { return nil }
    return Int((n*100).rounded())
}
private func amount(_ text:String,minimum:Int=0,maxValue:Int=9999) -> Int? {
    guard let n = Int(text.trimmingCharacters(in:.whitespacesAndNewlines)), n >= minimum, n <= maxValue else { return nil }
    return n
}
@MainActor private struct CategoryEditor: View {
    @ObservedObject var store: CajaStore
    let category: Categoria?
    @State private var name: String
    @State private var visible: Bool
    @State private var error = ""
    @Environment(\.dismiss) private var dismiss
    init(store:CajaStore,category:Categoria?) {
        self.store=store; self.category=category
        _name=State(initialValue:category?.name ?? ""); _visible=State(initialValue:category?.visible != 0)
    }
    var body: some View {
        EditorShell(store:store,title:category == nil ? "Crear categoría" : "Editar categoría",localError:error,save:submit) {
            LabeledField(label:"Nombre",value:$name)
            Panel { Toggle("Mostrar en caja",isOn:$visible) }
        }
    }
    private func submit() {
        let clean=name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count<=32 else { error="Escribe un nombre válido (máximo 32 caracteres)."; return }
        error=""
        var body:[String:Any]=["name":clean,"visible":visible]
        if let category { body["old"]=category.name }
        Task { if await store.mutate("category",body) { dismiss() } }
    }
}
@MainActor private struct RemoveCategoryEditor: View {
    @ObservedObject var store: CajaStore
    let category: Categoria
    @State private var retire = false
    @State private var destination = ""
    @State private var error = ""
    @Environment(\.dismiss) private var dismiss
    var affected:[Producto] { store.products.filter { $0.category == category.name } }
    var body: some View {
        EditorShell(store:store,title:"¿Eliminar \(category.name)?",localError:error,saveTitle:affected.isEmpty ? "Eliminar categoría" : retire ? "Retirar productos y eliminar" : "Mover y eliminar",save:submit) {
            Panel {
                VStack(alignment:.leading,spacing:12) {
                    if affected.isEmpty { Text("La categoría está vacía.") }
                    else {
                        Text(affected.map(\.name).joined(separator:", "))
                        Toggle("Retirar estos productos de la carta",isOn:$retire)
                        Text("Los pedidos y ventas se conservan.").font(.caption)
                        if !retire {
                            Picker("Mover productos a",selection:$destination) {
                                Text("Elige categoría").tag("")
                                ForEach(store.categories.filter { $0.name != category.name }) { c in Text(c.name).tag(c.name) }
                            }
                        }
                    }
                }
            }
        }
    }
    private func submit() {
        guard affected.isEmpty || retire || store.categories.contains(where:{$0.name==destination && $0.name != category.name}) else { error="Elige otra categoría o retira los productos."; return }
        var body:[String:Any]=["name":category.name,"products":affected.map(\.id).sorted()]
        if retire { body["retire_products"]=true } else if !destination.isEmpty { body["destination"]=destination }
        error=""
        Task { if await store.mutate("removeCategory",body) { dismiss() } }
    }
}
@MainActor private struct RemoveEditor: View {
    @ObservedObject var store:CajaStore
    let action:String
    let id:Int
    let title:String
    let message:String
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        EditorShell(store:store,title:"¿Retirar \(title)?",saveTitle:"Retirar",save:{ Task { if await store.mutate(action,["id":id]) { dismiss() } } }) {
            Panel { Text(message) }
        }
    }
}
@MainActor private struct AmountEditor: View {
    @ObservedObject var store:CajaStore
    let item:Insumo
    let action:String
    @State private var value:String
    @State private var error=""
    @Environment(\.dismiss) private var dismiss
    init(store:CajaStore,item:Insumo,action:String) {
        self.store=store; self.item=item; self.action=action
        _value=State(initialValue:action == "stockMinimum" ? String(item.minimum) : "1")
    }
    var body:some View {
        EditorShell(store:store,title:(action == "stockMinimum" ? "Stock mínimo" : action == "stockUse" ? "Registrar uso" : "Reponer")+" · "+item.name,localError:error,save:submit) {
            Panel { Text("Disponible: \(item.available) \(item.unit)") }
            LabeledField(label:action == "stockMinimum" ? "Mínimo" : "Cantidad",value:$value,keyboard:.numberPad)
        }
    }
    private func submit() {
        guard let n=amount(value,minimum:action == "stockMinimum" ? 0 : 1) else { error="Ingresa una cantidad válida."; return }
        error=""
        let field=action == "stockMinimum" ? "minimum" : "qty"
        Task { if await store.mutate(action,["id":item.id,field:n]) { dismiss() } }
    }
}
@MainActor private struct StockEditor: View {
    @ObservedObject var store:CajaStore
    @State private var name=""
    @State private var unit="unidades"
    @State private var stock="0"
    @State private var minimum="0"
    @State private var error=""
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        EditorShell(store:store,title:"Nuevo artículo de stock",localError:error,save:submit) {
            LabeledField(label:"Nombre",value:$name)
            LabeledField(label:"Unidad",value:$unit)
            LabeledField(label:"Stock inicial",value:$stock,keyboard:.numberPad)
            LabeledField(label:"Mínimo",value:$minimum,keyboard:.numberPad)
        }
    }
    private func submit() {
        guard !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,!unit.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
              let qty=amount(stock),let min=amount(minimum) else { error="Completa los campos. Usa cantidades entre 0 y 9999.";return }
        error=""
        Task { if await store.mutate("stockItem",["name":name,"unit":unit,"stock":qty,"minimum":min]) { dismiss() } }
    }
}
@MainActor private struct IngredientEditor: View {
    @ObservedObject var store:CajaStore
    let item:Insumo?
    let kind:String
    @State private var name:String
    @State private var unit:String
    @State private var stock="0"
    @State private var discount:String
    @State private var fee:String
    @State private var newFee:String
    @State private var enabled:Bool
    @State private var asExtra:Bool
    @State private var allBurgers:Bool
    @State private var error=""
    @Environment(\.dismiss) private var dismiss
    init(store:CajaStore,item:Insumo?,kind:String) {
        self.store=store;self.item=item;self.kind=kind
        let addon=item.flatMap { store.addon($0.id) }
        _name=State(initialValue:item?.name ?? "")
        _unit=State(initialValue:item?.unit ?? "porciones")
        _discount=State(initialValue:String(format:"%.2f",Double(item?.deduction ?? 0)/100))
        _fee=State(initialValue:String(format:"%.2f",Double(addon?.price ?? 0)/100))
        _newFee=State(initialValue:addon == nil ? "" : String(format:"%.2f",Double(addon?.price ?? 0)/100))
        _enabled=State(initialValue:addon?.enabled != 0)
        _asExtra=State(initialValue:addon?.kind == "Extra" && addon?.enabled == 1)
        _allBurgers=State(initialValue:item?.burger_default == 1)
    }
    var body:some View {
        EditorShell(store:store,title:"\(item == nil ? "Crear" : "Editar") \(kind.lowercased())",localError:error,save:submit) {
            LabeledField(label:"Nombre",value:$name)
            if kind == "Crema" { Panel { Toggle("Disponible en hamburguesas",isOn:$enabled) } }
            else if kind == "Extra" { LabeledField(label:"Precio del extra",value:$fee,keyboard:.decimalPad) }
            else {
                LabeledField(label:"Unidad",value:$unit)
                LabeledField(label:"Descuento al retirar una unidad",value:$discount,keyboard:.decimalPad)
                Panel {
                    VStack(alignment:.leading,spacing:12) {
                        Toggle("Ofrecer como extra",isOn:$asExtra)
                        Toggle("Incluir en todas las hamburguesas",isOn:$allBurgers)
                        Text("Añade una unidad a las recetas actuales y la sugiere en las nuevas. Al desmarcar, las recetas actuales conservan el ingrediente.").font(.caption)
                    }
                }
                if asExtra { LabeledField(label:"Precio como extra (opcional)",value:$newFee,keyboard:.decimalPad) }
            }
            if item == nil && kind != "Crema" { LabeledField(label:"Stock inicial",value:$stock,keyboard:.numberPad) }
        }
    }
    private func submit() {
        guard !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,!unit.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
              let qty=amount(stock),let d=cents(discount) else { error="Revisa el nombre, unidad, descuento y stock.";return }
        var body:[String:Any]=["name":name,"unit":unit,"stock":qty,"deduction":kind == "Crema" ? 0 : d]
        if let item { body["id"]=item.id } else { body["minimum"]=0 }
        if kind == "Ingrediente" {
            body["as_extra"]=asExtra;body["all_burgers"]=allBurgers
            if asExtra && !newFee.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                guard let f=cents(newFee) else { error="Ingresa un precio válido para el extra.";return }
                body["fee"]=f
            }
        } else {
            guard let f=cents(fee) else { error="Ingresa un precio válido.";return }
            body["kind"]=kind;body["fee"]=kind == "Crema" ? 0 : f;body["enabled"]=enabled
        }
        error=""
        Task { if await store.mutate("ingredient",body) { dismiss() } }
    }
}
@MainActor private struct ProductEditor: View {
    @ObservedObject var store:CajaStore
    let product:Producto?
    @State private var category:String
    @State private var form:String
    @State private var name:String
    @State private var price:String
    @State private var photo:String
    @State private var volume:String
    @State private var temperature:String
    @State private var stock="0"
    @State private var recipe:[Int:Int]
    @State private var selectedPhoto:PhotosPickerItem?
    @State private var error=""
    @State private var loadingPhoto=false
    @Environment(\.dismiss) private var dismiss
    init(store:CajaStore,category:String,product:Producto?) {
        self.store=store;self.product=product
        _category=State(initialValue:category)
        _form=State(initialValue:product?.form ?? store.categories.first { $0.name == category }?.form ?? "unit")
        _name=State(initialValue:product?.name ?? "")
        _price=State(initialValue:product.map { String(format:"%.2f",Double($0.price)/100) } ?? "")
        _photo=State(initialValue:product?.photo ?? "")
        _volume=State(initialValue:product?.volume ?? "")
        _temperature=State(initialValue:product?.temperature ?? "Ambas")
        _recipe=State(initialValue:product.map { p in Dictionary(uniqueKeysWithValues:store.recipe(p.id).map { ($0.ingredient_id,$0.qty) }) } ?? Dictionary(uniqueKeysWithValues:store.recipeIngredients.filter { $0.burger_default == 1 }.map { ($0.id,1) }))
    }
    var body:some View {
        EditorShell(store:store,title:product == nil ? "Crear producto" : "Editar producto",localError:error,save:submit) {
            Panel {
                VStack(alignment:.leading,spacing:10) {
                    Picker("Categoría de caja",selection:$category) { ForEach(store.categories) { c in Text(c.name).tag(c.name) } }
                    if product == nil {
                        Picker("Tipo de producto",selection:$form) {
                            Text("Hamburguesa").tag("burger");Text("Bebida").tag("drink");Text("Acompañamiento").tag("side");Text("Otro producto por unidad").tag("unit")
                        }
                    }
                }
            }
            LabeledField(label:"Nombre",value:$name)
            LabeledField(label:"Precio",value:$price,keyboard:.decimalPad)
            if form == "drink" {
                LabeledField(label:"Contenido (ej. 500 ml o 12 oz)",value:$volume)
                Panel { Picker("Temperatura disponible",selection:$temperature) { ForEach(["Ambas","Helada","Sin helar"],id:\.self) { Text($0).tag($0) } } }
            }
            if form != "burger" && product == nil { LabeledField(label:"Stock inicial (unidades)",value:$stock,keyboard:.numberPad) }
            if form == "burger" {
                Panel {
                    VStack(alignment:.leading,spacing:12) {
                        Text("Ingredientes de la hamburguesa").font(.headline)
                        ForEach(store.recipeIngredients) { i in
                            Toggle(i.name,isOn:Binding(get:{recipe[i.id] != nil},set:{ if $0 {recipe[i.id]=1} else {recipe.removeValue(forKey:i.id)} }))
                            if recipe[i.id] != nil {
                                Stepper("Cantidad: \(recipe[i.id,default:1])",value:Binding(get:{recipe[i.id,default:1]},set:{recipe[i.id]=$0}),in:1...999)
                            }
                        }
                    }
                }
            }
            if !photo.isEmpty {
                GeometryReader { g in Photo(value:photo).frame(width:g.size.width,height:g.size.height).clipped() }.frame(height:160).clipShape(RoundedRectangle(cornerRadius:12))
            }
            PhotosPicker(selection:$selectedPhoto,matching:.images) { Label(photo.isEmpty ? "Elegir foto" : "Cambiar foto",systemImage:"photo.badge.plus") }.buttonStyle(Outline())
            if loadingPhoto { ProgressView("Preparando fotografía…") }
            if !photo.isEmpty { Button("Quitar foto") { photo="" }.buttonStyle(Outline()) }
        }.onChange(of:selectedPhoto) { item in
            guard let item else { return }
            loadingPhoto=true
            Task {
                defer { loadingPhoto=false }
                do {
                    guard let data=try await item.loadTransferable(type:Data.self),let image=UIImage(data:data) else { error="No se pudo abrir la imagen.";return }
                    let size=image.size
                    let scale=min(1,1200/max(size.width,size.height))
                    let format=UIGraphicsImageRendererFormat();format.scale=1
                    let resized=UIGraphicsImageRenderer(size:CGSize(width:max(1,size.width*scale),height:max(1,size.height*scale)),format:format).image { _ in image.draw(in:CGRect(x:0,y:0,width:max(1,size.width*scale),height:max(1,size.height*scale))) }
                    guard let jpeg=resized.jpegData(compressionQuality:0.75),jpeg.count<=1_000_000 else { error="La foto supera 1 MB.";return }
                    photo="data:image/jpeg;base64,"+jpeg.base64EncodedString();error=""
                } catch { self.error=error.localizedDescription }
            }
        }
    }
    private func submit() {
        guard !loadingPhoto,!name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,let p=cents(price),p>0,let qty=amount(stock),store.categories.contains(where:{$0.name==category}) else { error="Revisa nombre, precio, categoría, foto y stock.";return }
        guard form != "burger" || !recipe.isEmpty else { error="Selecciona al menos un ingrediente.";return }
        let content=volume.trimmingCharacters(in:.whitespacesAndNewlines)
        if form == "drink" {
            let valid=content.range(of:"^[0-9]+([.,][0-9]+)?\\s*(ml|oz)$",options:[.regularExpression,.caseInsensitive]) != nil
            let number=Double(content.lowercased().replacingOccurrences(of:"ml",with:"").replacingOccurrences(of:"oz",with:"").trimmingCharacters(in:.whitespaces).replacingOccurrences(of:",",with:"."))
            guard (valid && (number ?? 0)>0) || (product?.volume == content && !content.isEmpty) else { error="Indica un contenido mayor que cero en ml u oz.";return }
        }
        var body:[String:Any]=["name":name,"category":category,"form":form,"price":p,"photo":photo,"stock":qty,"volume":form == "drink" ? content : "","temperature":form == "drink" ? temperature : "Ambas","recipe":recipe.keys.sorted().map { ["id":$0,"qty":recipe[$0,default:1]] }]
        if let product { body["id"]=product.id }
        error=""
        Task { if await store.mutate("product",body) { dismiss() } }
    }
}
