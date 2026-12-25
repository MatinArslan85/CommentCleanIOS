import SwiftUI

struct AccountsTabView: View {
    @Bindable var store: AppStore
    @State private var ytTokenInput = ""
    @State private var showTokenEditor = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Giriş məlumatlarınız heç bir serverə göndərilmir. Tətbiq yalnız bu cihazdakı lokal WKWebView sessiyasından istifadə edir.")
                        .font(.system(size: 13))
                        .foregroundStyle(M3Color.textMuted)

                    syncLimitCard

                    ForEach(SocialPlatform.allCases) { platform in
                        accountCard(for: platform)
                    }

                    archiveImportCard
                    comingSoonCard
                }
                .padding(16)
            }
            .background(M3Color.shell.ignoresSafeArea())
            .navigationTitle("Hesablar və Sinxron")
        }
    }

    private var syncLimitCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Sinxron limiti (hər dəfə)")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(M3Color.text)
                Spacer()
                Text("Maks. \(store.syncMaxLimit) şərh")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(M3Color.primary)
            }
            HStack(spacing: 8) {
                ForEach([100, 300, 500, 1000], id: \.self) { limit in
                    let selected = store.syncMaxLimit == limit
                    Button {
                        store.syncMaxLimit = limit
                    } label: {
                        Text("\(limit)")
                            .font(.system(size: 12.5, weight: selected ? .bold : .medium))
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .background(selected ? M3Color.primaryContainer : M3Color.shell)
                            .foregroundStyle(selected ? M3Color.onPrimaryContainer : M3Color.textSecondary)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(selected ? Color.clear : M3Color.outline, lineWidth: 1)
                            )
                    }
                }
            }
            Text("Bütün 5–10 illik tarixçəni saniyələr içində çəkmək üçün aşağıdakı Rəsmi Arxiv İdxalından (Google Takeout CSV) da istifadə edə bilərsiniz.")
                .font(.system(size: 11.5))
                .foregroundStyle(M3Color.textMuted)
        }
        .padding(14)
        .m3Card(cornerRadius: 16)
    }

    private func accountCard(for platform: SocialPlatform) -> some View {
        let account = store.accounts.first(where: { $0.platform == platform })
        let status = account?.status ?? .disconnected
        let isSyncing = store.syncingPlatform == platform

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                PlatformBadge(platform: platform)
                VStack(alignment: .leading, spacing: 2) {
                    Text(platform == .youtube ? "YouTube (Google)" : "Instagram")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(M3Color.text)
                    Text(account?.username ?? platform.subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(M3Color.textMuted)
                }
                Spacer()
                Text(status.label)
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(status == .connected ? M3Color.safeBg : (status == .syncing ? M3Color.primaryContainer : Color(hex: 0xEEF2F6)))
                    .foregroundStyle(status == .connected ? M3Color.safeText : (status == .syncing ? M3Color.onPrimaryContainer : M3Color.textSecondary))
                    .clipShape(Capsule())
            }

            HStack(spacing: 6) {
                Image(systemName: "clock")
                    .font(.system(size: 11))
                Text("Son sinxron: \(account?.lastSyncedAt.map { AzDateFormatter.formatDate($0) } ?? "Hələ edilməyib")")
                    .font(.system(size: 12))
            }
            .foregroundStyle(M3Color.textMuted)

            HStack(spacing: 8) {
                Button {
                    store.activeLoginPlatform = platform
                } label: {
                    Text("Daxil Ol")
                        .font(.system(size: 12.5, weight: .semibold))
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(M3Color.primary)
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                }

                Button {
                    Task { await store.verifyAccount(platform) }
                } label: {
                    Text("Yoxla")
                        .font(.system(size: 12.5, weight: .semibold))
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(Color.white)
                        .foregroundStyle(M3Color.textSecondary)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(M3Color.outlineStrong, lineWidth: 1))
                }

                Button {
                    Task { await store.syncAccount(platform) }
                } label: {
                    HStack(spacing: 5) {
                        if isSyncing {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 11))
                        }
                        Text(isSyncing ? "Çəkilir..." : "Sinxron Et")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background(M3Color.primaryContainer)
                    .foregroundStyle(M3Color.onPrimaryContainer)
                    .clipShape(Capsule())
                }
                .disabled(isSyncing)
            }

            if platform == .youtube {
                DisclosureGroup(isExpanded: $showTokenEditor) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("OAuth Access Token əlavə etsəniz, şərhlər birbaşa rəsmi YouTube Data API v3 (comments.delete) ilə silinəcək. Token iOS Keychain-də saxlanılır.")
                            .font(.system(size: 12))
                            .foregroundStyle(M3Color.textMuted)
                        HStack(spacing: 8) {
                            SecureField("ya29.a0...", text: $ytTokenInput)
                                .font(.system(size: 13))
                                .padding(.horizontal, 12)
                                .frame(height: 38)
                                .m3Card(cornerRadius: 10, borderColor: M3Color.outlineStrong)
                            Button("Saxla") {
                                store.saveYouTubeToken(ytTokenInput)
                                ytTokenInput = ""
                            }
                            .font(.system(size: 12.5, weight: .semibold))
                            .padding(.horizontal, 14)
                            .frame(height: 38)
                            .background(M3Color.primaryContainer)
                            .foregroundStyle(M3Color.onPrimaryContainer)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        if account?.hasApiToken == true {
                            HStack {
                                Label("Keychain token aktivdir", systemImage: "key.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(M3Color.safeText)
                                Spacer()
                                Button("Tokeni sil") {
                                    store.saveYouTubeToken("")
                                }
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(M3Color.dangerText)
                            }
                        }
                    }
                    .padding(.top, 8)
                } label: {
                    Label("YouTube Data API v3 Token (İstəyə bağlı)", systemImage: "key")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(M3Color.textSecondary)
                }
                .padding(12)
                .m3Card(cornerRadius: 12, background: M3Color.shell)
            }
        }
        .padding(16)
        .m3Card(cornerRadius: 18)
    }

    private var archiveImportCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Rəsmi Arxiv İdxalı (Files)")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(M3Color.text)
            Text("Google Takeout comments.csv və Meta Instagram comments.json fayllarını birbaşa idxal edin. Azərbaycan hərfləri (UTF-8 / mojibake) avtomatik düzəldilir.")
                .font(.system(size: 12.5))
                .foregroundStyle(M3Color.textMuted)
            Button {
                store.showImportPicker = true
            } label: {
                Label("Arxiv Faylı Seç", systemImage: "folder.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 14)
                    .frame(height: 38)
                    .background(M3Color.primary)
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .m3Card(cornerRadius: 18)
    }

    private var comingSoonCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("GƏLƏCƏK MODULLAR")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(M3Color.textMuted)
            HStack {
                Text("TikTok")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(M3Color.textSecondary)
                Spacer()
                Text("Tezliklə")
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color(hex: 0xEEF2F6))
                    .foregroundStyle(M3Color.textMuted)
                    .clipShape(Capsule())
            }
            Divider()
            HStack {
                Text("X (Twitter)")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(M3Color.textSecondary)
                Spacer()
                Text("Tezliklə")
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color(hex: 0xEEF2F6))
                    .foregroundStyle(M3Color.textMuted)
                    .clipShape(Capsule())
            }
        }
        .padding(16)
        .m3Card(cornerRadius: 18, background: Color(hex: 0xF4F6F9))
    }
}
