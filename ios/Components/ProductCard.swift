import SwiftUI

struct ProductCard: View {
    let p: Producto
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            GeometryReader { g in PhotoView(value:p.photo ?? "").frame(width:g.size.width,height:g.size.height).clipped() }.frame(height:140)
            VStack(alignment:.leading,spacing:5) {
                Text(p.name).font(.headline).lineLimit(2)
                if !p.volume.isEmpty { Text(p.volume).font(.caption) }
                Text(money(p.price)).font(.subheadline.bold()).foregroundStyle(ember)
            }.padding(12).frame(maxWidth:.infinity,alignment:.leading)
        }.background(.white).clipShape(RoundedRectangle(cornerRadius:15))
            .overlay(RoundedRectangle(cornerRadius:15).stroke(edge))
    }
}
