import SwiftUI
import UIKit

struct PhotoView: View {
    let value: String
    @ViewBuilder var body: some View {
        if value.hasPrefix("data:image/"), let comma = value.firstIndex(of: ","),
           let data = Data(base64Encoded: String(value[value.index(after: comma)...])),
           let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFill()
        } else if value.hasPrefix("https://"), let url = URL(string: value) {
            AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: { placeholder }
        } else if ["clasica","cheese","papas","limonada"].contains(value),
                  let image = UIImage(named: value) {
            Image(uiImage: image).resizable().scaledToFill()
        } else { placeholder }
    }
    private var placeholder: some View {
        ZStack { cream; Image(systemName: "fork.knife").font(.largeTitle).foregroundStyle(ember) }
    }
}
