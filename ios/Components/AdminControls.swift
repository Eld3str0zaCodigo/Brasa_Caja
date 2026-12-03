import SwiftUI

@MainActor struct AdminControls {
    let busy: Bool
    @Binding var editor: Editor?

    func create(_ text:String,_ item:Editor) -> some View {
        Button { editor = item } label: { Label(text,systemImage:"plus").frame(maxWidth:.infinity) }.buttonStyle(PrimaryButtonStyle()).disabled(busy)
    }
    func editRow(_ title:String,_ subtitle:String,_ item:Editor) -> some View {
        Button { editor = item } label: {
            HStack {
                VStack(alignment:.leading,spacing:5) { Text(title).font(.headline); Text(subtitle).font(.subheadline).foregroundStyle(.secondary) }
                Spacer(); Image(systemName:"square.and.pencil").foregroundStyle(ember)
            }
        }.buttonStyle(.plain).disabled(busy)
    }
    func trash(_ action:String,_ id:Int,_ name:String,_ detail:String) -> some View {
        Button { editor = .remove(action,id,name,detail) } label: { Image(systemName:"trash").padding(7) }.buttonStyle(.plain).foregroundStyle(ember).disabled(busy).accessibilityLabel("Retirar \(name)")
    }
}
