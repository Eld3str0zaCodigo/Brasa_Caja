import SwiftUI

@MainActor struct RemoveEditor: View {
    @ObservedObject var store:AppViewModel
    let action:String
    let id:Int
    let title:String
    let message:String
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        EditorShell(store:store,title:"¿Retirar \(title)?",saveTitle:"Retirar",save:{ Task { if await store.mutate(action,["id":id]) { dismiss() } } }) {
            Panel { Text(message) }
        }
    }
}
