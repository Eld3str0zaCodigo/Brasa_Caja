import SwiftUI

@MainActor struct EditorShell<Content:View>: View {
    @ObservedObject var store: AppViewModel
    let title: String
    let localError: String
    let saveTitle: String
    let save: ()->Void
    let content: Content
    @Environment(\.dismiss) private var dismiss
    init(store:AppViewModel,title:String,localError:String="",saveTitle:String="Guardar",save:@escaping ()->Void,@ViewBuilder content:()->Content) {
        self.store = store; self.title = title; self.localError = localError; self.saveTitle = saveTitle; self.save = save; self.content = content()
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    Heading(title)
                    content
                    if !localError.isEmpty || !store.error.isEmpty { Text(localError.isEmpty ? store.error : localError).font(.subheadline).foregroundStyle(ember) }
                    Button(action:save) {
                        HStack { if store.busy { ProgressView().tint(.white) }; Text(saveTitle) }.frame(maxWidth:.infinity)
                    }.buttonStyle(PrimaryButtonStyle()).disabled(store.busy)
                }.padding(16).frame(maxWidth:600)
            }.background(cream).navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Cancelar") { dismiss() }.disabled(store.busy) } }
        }.interactiveDismissDisabled(store.busy)
    }
}
