import SwiftUI

@main
struct CommentCleanIOSApp: App {
    @State private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            RootTabView(store: store)
                .tint(M3Color.primary)
                .preferredColorScheme(.light)
        }
    }
}
