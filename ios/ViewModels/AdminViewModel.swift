import Foundation

struct AdminViewModel {
    let state: Estado?
    var ingredients: [Insumo] { state?.ingredients ?? [] }
    var categories: [Categoria] { state?.categories ?? [] }
    var addons: [Opcion] { state?.addons ?? [] }

    func addon(_ id: Int) -> Opcion? { addons.first { $0.id == id } }

    var recipeIngredients: [Insumo] {
        ingredients.filter { $0.stock_only == 0 && $0.packaged == 0 && addon($0.id)?.kind != "Crema" }
    }

    var lowStock: [Insumo] {
        ingredients.filter { addon($0.id)?.kind != "Crema" && $0.available <= $0.minimum }
            .sorted { $0.available < $1.available }
    }

    func selectedCategory(_ name: String) -> String {
        categories.contains { $0.name == name } ? name :
            (categories.first { $0.form == "burger" }?.name ?? categories.first?.name ?? "")
    }
}

func cents(_ text:String) -> Int? {
    let cleaned = text.trimmingCharacters(in:.whitespacesAndNewlines).replacingOccurrences(of:",",with:".")
    guard cleaned.range(of:"^[0-9]{1,5}(\\.[0-9]{1,2})?$",options:.regularExpression) != nil,
          let n = Double(cleaned), n.isFinite, n >= 0, n <= 10000 else { return nil }
    return Int((n*100).rounded())
}
func amount(_ text:String,minimum:Int=0,maxValue:Int=9999) -> Int? {
    guard let n = Int(text.trimmingCharacters(in:.whitespacesAndNewlines)), n >= minimum, n <= maxValue else { return nil }
    return n
}
