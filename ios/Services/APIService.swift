import Foundation

struct Mensaje: Decodable { let message: String }
struct Fallo: Decodable { let error: String }
struct ErrorAPI: LocalizedError {
    let mensaje: String
    var codigo: Int = 0
    var errorDescription: String? { mensaje }
}
struct APIService {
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
