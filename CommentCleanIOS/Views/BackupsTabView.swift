import SwiftUI

struct BackupsTabView: View {
    @Bindable var store: AppStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Hər silinən şərhin nüsxəsi silinməzdən əvvəl avtomatik buraya yazılır.")
                        .font(.system(size: 13))
                        .foregroundStyle(M3Color.textMuted)

                    HStack(spacing: 10) {
                        ShareLink(item: store.backupExportURL(csv: true)) {
                            Label("CSV Paylaş", systemImage: "square.and.arrow.up")
                                .font(.system(size: 13, weight: .semibold))
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background(M3Color.primary)
                                .foregroundStyle(.white)
                                .clipShape(Capsule())
                        }
                        ShareLink(item: store.backupExportURL(csv: false)) {
                            Label("JSON Paylaş", systemImage: "doc.badge.arrow.up")
                                .font(.system(size: 13, weight: .semibold))
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background(M3Color.primaryContainer)
                                .foregroundStyle(M3Color.onPrimaryContainer)
                                .clipShape(Capsule())
                        }
                    }
                    .disabled(store.backups.isEmpty)

                    if store.backups.isEmpty {
                        Text("Hələ heç bir şərh silinməyib. İlk silmə əməliyyatından sonra nüsxələr burada görünəcək.")
                            .font(.system(size: 13.5))
                            .foregroundStyle(M3Color.onPrimaryContainer)
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .m3Card(cornerRadius: 16, borderColor: M3Color.primaryContainer, background: M3Color.surfaceVariant)
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(store.backups) { b in
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        PlatformBadge(platform: b.platform)
                                        Text(b.deleteMode.label)
                                            .font(.system(size: 11, weight: .semibold))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(b.deleteMode == .live ? M3Color.dangerBg : M3Color.safeBg)
                                            .foregroundStyle(b.deleteMode == .live ? M3Color.dangerText : M3Color.safeText)
                                            .clipShape(Capsule())
                                        Spacer()
                                        Text(AzDateFormatter.formatDate(b.backedUpAt))
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(M3Color.textMuted)
                                    }

                                    Text(b.commentText)
                                        .font(.system(size: 14))
                                        .foregroundStyle(M3Color.text)

                                    if let urlStr = b.targetUrl, let url = URL(string: urlStr) {
                                        Link(destination: url) {
                                            HStack(spacing: 4) {
                                                Text(b.targetTitle ?? "Keçid")
                                                    .lineLimit(1)
                                                Image(systemName: "arrow.up.right.square")
                                                    .font(.system(size: 11))
                                            }
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(M3Color.primary)
                                        }
                                    }
                                }
                                .padding(14)
                                .m3Card(cornerRadius: 16)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(M3Color.shell.ignoresSafeArea())
            .navigationTitle("Ehtiyat Arxiv")
        }
    }
}
