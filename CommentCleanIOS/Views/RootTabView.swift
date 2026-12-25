import SwiftUI
import UniformTypeIdentifiers

struct RootTabView: View {
    @Bindable var store: AppStore
    @State private var selectedTab = 0

    var body: some View {
        ZStack(alignment: .top) {
            TabView(selection: $selectedTab) {
                CommentsTabView(store: store, openAccountsTab: { selectedTab = 1 }, openQueueTab: { selectedTab = 2 })
                    .tabItem {
                        Label("Şərhlərim", systemImage: "bubble.left.and.text.bubble.right")
                    }
                    .tag(0)

                AccountsTabView(store: store)
                    .tabItem {
                        Label("Hesablar", systemImage: "person.crop.circle")
                    }
                    .tag(1)

                QueueTabView(store: store)
                    .tabItem {
                        Label("Növbə", systemImage: "checklist")
                    }
                    .badge(store.queuedCount)
                    .tag(2)

                BackupsTabView(store: store)
                    .tabItem {
                        Label("Arxiv", systemImage: "archivebox")
                    }
                    .badge(store.stats.backupCount)
                    .tag(3)
            }

            if let toast = store.toast {
                Text(toast.text)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .background(toast.isError ? M3Color.dangerText : M3Color.onPrimaryContainer)
                    .clipShape(Capsule())
                    .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.28), value: store.toast?.text)
        .fileImporter(
            isPresented: $store.showImportPicker,
            allowedContentTypes: [.json, .commaSeparatedText, .plainText],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let first = urls.first {
                    store.importFile(from: first)
                }
            case .failure(let error):
                store.showToast(error.localizedDescription, isError: true)
            }
        }
        .sheet(item: $store.activeLoginPlatform) { platform in
            WebLoginSheet(store: store, platform: platform)
        }
    }
}
