import Foundation

struct AuthViewModel {
    let api: APIService

    func authenticate(_ user: String, _ password: String, _ role: String) async throws -> (Sesion, Estado) {
        let account: Sesion = try await api.solicitar("login", datos: [
            "user": user.trimmingCharacters(in: .whitespacesAndNewlines),
            "password": password
        ])
        if account.role != role {
            let _: Mensaje = try await api.solicitar("logout", token: account.token, datos: [:])
            throw ErrorAPI(mensaje: "Elige el área correspondiente a esta cuenta.")
        }
        let snapshot: Estado = try await api.solicitar("state", token: account.token)
        return (account, snapshot)
    }

    func logout(_ session: Sesion) async throws {
        let _: Mensaje = try await api.solicitar("logout", token: session.token, datos: [:])
    }
}

extension AppViewModel {
    func login(_ user: String, _ password: String, _ role: String) async {
        guard !busy else { return }
        error = ""
        guard !user.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !password.isEmpty else {
            error = "Ingresa tu usuario y contraseña."
            return
        }
        busy = true
        defer { busy = false }
        do {
            let (account, snapshot) = try await auth.authenticate(user, password, role)
            state = snapshot
            session = account
        } catch { self.error = error.localizedDescription }
    }

    func logout() async {
        guard let s = session, !busy else { return }
        busy = true
        invalidateRefresh()
        defer { busy = false }
        do {
            try await auth.logout(s)
            clearSession()
            error = ""
            message = ""
        } catch { handle(error) }
    }
}
