import SwiftUI

@main @MainActor struct BrasaCajaApp: App {
    @StateObject private var store = AppViewModel()
    var body: some Scene {
        WindowGroup {
            Group {
                if let s = store.session { WorkspaceView(store:store, session:s).id(s.token) }
                else { LoginView(store:store) }
            }
            .preferredColorScheme(.light).tint(ember).foregroundStyle(ink)
        }
    }
}
