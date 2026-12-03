import SwiftUI
import UIKit

struct CustomTextField<Content: View>: View {
    let icon: String
    let content: Content
    init(_ icon: String, @ViewBuilder content: () -> Content) { self.icon = icon; self.content = content() }
    var body: some View {
        HStack { Image(systemName: icon).foregroundStyle(ink); content }
            .padding(14).background(.white, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(edge))
    }
}

struct LabeledField: View {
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
