import SwiftUI
import WebKit

struct PlatformWebViewRepresentable: UIViewRepresentable {
    let automator: SocialWebAutomator
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView {
        automator.detachFromOffscreenIfNeeded(webView)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct WebLoginSheet: View {
    @Bindable var store: AppStore
    let platform: SocialPlatform
    @Environment(\.dismiss) private var dismiss

    @State private var isDesktop = false
    @State private var isResetting = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Button {
                        let wv = store.automator.webView(for: platform)
                        if wv.canGoBack { wv.goBack() }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 13, weight: .semibold))
                    }

                    HStack(spacing: 5) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(M3Color.safeText)
                        Text(platform.loginURL.host ?? platform.title)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(M3Color.textSecondary)
                            .lineLimit(1)
                    }

                    Spacer()

                    Button {
                        isDesktop = store.automator.toggleContentMode(for: platform)
                    } label: {
                        Text(isDesktop ? "Masaüstü" : "Mobil")
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.white)
                            .foregroundStyle(M3Color.primary)
                            .clipShape(Capsule())
                    }

                    Button {
                        Task {
                            isResetting = true
                            await store.automator.resetSession(for: platform)
                            isResetting = false
                            store.showToast("\(platform.title) cookie və keş təmizləndi.")
                        }
                    } label: {
                        Text(isResetting ? "..." : "Sıfırla")
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(M3Color.dangerBg)
                            .foregroundStyle(M3Color.dangerText)
                            .clipShape(Capsule())
                    }
                    .disabled(isResetting)

                    Button {
                        store.automator.webView(for: platform).reload()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 13, weight: .semibold))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(M3Color.surfaceVariant)

                if platform == .instagram {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(M3Color.primary)
                        Text("İlk açılışda yuxarıdan \"Sıfırla\" basıb təmiz Masaüstü rejimində giriş edin (Authenticator 6 rəqəmli kodla).")
                            .font(.system(size: 11.5))
                            .foregroundStyle(M3Color.onPrimaryContainer)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(M3Color.primaryContainer.opacity(0.6))
                }

                PlatformWebViewRepresentable(automator: store.automator, webView: store.automator.webView(for: platform))
                    .ignoresSafeArea(edges: .bottom)

                HStack(spacing: 10) {
                    Button {
                        Task { await store.verifyAccount(platform) }
                    } label: {
                        Text("Sessiyanı Yoxla")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .background(M3Color.surfaceVariant)
                            .foregroundStyle(M3Color.text)
                            .clipShape(Capsule())
                    }

                    Button {
                        Task {
                            await store.syncAccount(platform)
                            dismiss()
                        }
                    } label: {
                        Text("Şərhləri Çək")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .background(M3Color.primary)
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }
                }
                .padding(14)
                .background(Color.white)
                .overlay(alignment: .top) { Divider() }
            }
            .navigationTitle("\(platform.title) Sessiyası")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Bağla") { dismiss() }
                }
            }
            .onAppear {
                isDesktop = store.automator.isDesktopMode(for: platform)
            }
        }
    }
}
