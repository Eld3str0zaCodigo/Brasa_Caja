import SwiftUI
import UIKit
import PhotosUI

@MainActor struct ProductEditor: View {
    @ObservedObject var store:AppViewModel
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
    init(store:AppViewModel,category:String,product:Producto?) {
        self.store=store;self.product=product
        _category=State(initialValue:category)
        _form=State(initialValue:product?.form ?? store.categories.first { $0.name == category }?.form ?? "unit")
        _name=State(initialValue:product?.name ?? "")
        _price=State(initialValue:product.map { String(format:"%.2f",Double($0.price)/100) } ?? "")
        _photo=State(initialValue:product?.photo ?? "")
        _volume=State(initialValue:product?.volume ?? "")
        _temperature=State(initialValue:product?.temperature ?? "Ambas")
        _recipe=State(initialValue:product.map { p in Dictionary(uniqueKeysWithValues:store.caja.recipe(p.id).map { ($0.ingredient_id,$0.qty) }) } ?? Dictionary(uniqueKeysWithValues:store.admin.recipeIngredients.filter { $0.burger_default == 1 }.map { ($0.id,1) }))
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
                        ForEach(store.admin.recipeIngredients) { i in
                            Toggle(i.name,isOn:Binding(get:{recipe[i.id] != nil},set:{ if $0 {recipe[i.id]=1} else {recipe.removeValue(forKey:i.id)} }))
                            if recipe[i.id] != nil {
                                Stepper("Cantidad: \(recipe[i.id,default:1])",value:Binding(get:{recipe[i.id,default:1]},set:{recipe[i.id]=$0}),in:1...999)
                            }
                        }
                    }
                }
            }
            if !photo.isEmpty {
                GeometryReader { g in PhotoView(value:photo).frame(width:g.size.width,height:g.size.height).clipped() }.frame(height:160).clipShape(RoundedRectangle(cornerRadius:12))
            }
            PhotosPicker(selection:$selectedPhoto,matching:.images) { Label(photo.isEmpty ? "Elegir foto" : "Cambiar foto",systemImage:"photo.badge.plus") }.buttonStyle(OutlineButtonStyle())
            if loadingPhoto { ProgressView("Preparando fotografía…") }
            if !photo.isEmpty { Button("Quitar foto") { photo="" }.buttonStyle(OutlineButtonStyle()) }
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
