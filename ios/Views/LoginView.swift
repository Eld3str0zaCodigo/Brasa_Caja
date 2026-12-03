import SwiftUI

struct Area: Identifiable {
    let id, title, icon: String
    static let all = [Area(id:"caja",title:"Caja",icon:"creditcard"), Area(id:"cocina",title:"Cocina",icon:"fork.knife"), Area(id:"admin",title:"Administración",icon:"storefront")]
}

@MainActor struct LoginView: View {
    @ObservedObject var store: AppViewModel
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
                            PhotoView(value:"clasica").frame(width:p.size.width,height:p.size.height).clipped()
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
                    CustomTextField("person") { TextField("Usuario",text:$user).textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled() }
                    CustomTextField("lock") {
                        Group {
                            if show { TextField("Contraseña",text:$password) }
                            else { SecureField("Contraseña",text:$password) }
                        }.textContentType(.password).textInputAutocapitalization(.never).autocorrectionDisabled().onSubmit { signIn() }
                        Button { show.toggle() } label: { Image(systemName:show ? "eye.slash" : "eye") }.buttonStyle(.plain).accessibilityLabel("Mostrar u ocultar contraseña")
                    }
                    if !store.error.isEmpty { Text(store.error).foregroundStyle(ember).font(.subheadline) }
                    Button { signIn() } label: {
                        HStack { if store.busy { ProgressView().tint(.white) }; Text(store.busy ? "Ingresando…" : "Ingresar a \(area == "admin" ? "administración" : area)") }.frame(maxWidth:.infinity)
                    }.buttonStyle(PrimaryButtonStyle())
                }.disabled(store.busy).frame(maxWidth:430).padding(20)
                    .frame(maxWidth:.infinity,minHeight:g.size.height)
            }
        }.background(cream.ignoresSafeArea())
    }
    private func signIn() { Task { await store.login(user,password,area); if store.session != nil { password = "" } } }
}
