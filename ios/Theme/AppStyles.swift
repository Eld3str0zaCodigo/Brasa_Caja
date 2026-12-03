import SwiftUI

struct Panel<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        content.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(edge, lineWidth: 1))
    }
}

struct Heading: View {
    let text: String
    init(_ text:String) { self.text = text }
    var body: some View { Text(text).font(.system(size:30,weight:.heavy)).tracking(-0.7).frame(maxWidth:.infinity,alignment:.leading) }
}
struct Chips: View {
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

func money(_ n: Int) -> String { String(format: "S/ %.2f", Double(n)/100) }
