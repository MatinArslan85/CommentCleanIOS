import CryptoKit
import Foundation
import UIKit
import WebKit

enum SocialAutomationError: LocalizedError {
    case actionRequired(platform: SocialPlatform, message: String)
    case itemNotFound(String)
    case apiError(String)
    case navigationTimeout

    var errorDescription: String? {
        switch self {
        case .actionRequired(_, let message): message
        case .itemNotFound(let msg): msg
        case .apiError(let msg): msg
        case .navigationTimeout: "Səhifə vaxtında yüklənmədi."
        }
    }
}

@MainActor
final class SocialWebAutomator: NSObject, WKNavigationDelegate, WKUIDelegate {
    private var webViews: [SocialPlatform: WKWebView] = [:]
    private var pendingNavigations: [ObjectIdentifier: CheckedContinuation<Void, Error>] = [:]
    private var offscreenHost: UIView?
    private var preferDesktopMode: [SocialPlatform: Bool] = [
        .instagram: true,
        .youtube: false,
    ]

    /// Ensures a detached WKWebView has a real layout frame inside the active window
    /// so iOS WebKit executes layout, scrolling, and Google/Meta JS click handlers reliably.
    func attachOffscreenIfNeeded(_ wv: WKWebView) {
        if wv.window != nil { return }
        guard let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows)
            .first(where: \.isKeyWindow) else {
            if wv.frame.width < 100 {
                wv.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
            }
            return
        }
        let host: UIView
        if let existing = offscreenHost, existing.window === window {
            host = existing
        } else {
            let v = UIView(frame: CGRect(x: -420, y: 0, width: 390, height: 844))
            v.alpha = 0.01
            v.isUserInteractionEnabled = false
            window.addSubview(v)
            offscreenHost = v
            host = v
        }
        wv.frame = host.bounds
        if wv.superview !== host {
            host.addSubview(wv)
        }
        wv.layoutIfNeeded()
    }

    func detachFromOffscreenIfNeeded(_ wv: WKWebView) {
        if let host = offscreenHost, wv.superview === host {
            wv.removeFromSuperview()
        }
    }

    func isDesktopMode(for platform: SocialPlatform) -> Bool {
        preferDesktopMode[platform] ?? false
    }

    @discardableResult
    func toggleContentMode(for platform: SocialPlatform) -> Bool {
        let next = !(preferDesktopMode[platform] ?? false)
        preferDesktopMode[platform] = next
        if let wv = webViews[platform] {
            wv.configuration.defaultWebpagePreferences.preferredContentMode = next ? .desktop : .mobile
            let target = wv.url ?? platform.loginURL
            wv.load(URLRequest(url: target))
        }
        return next
    }

    func resetSession(for platform: SocialPlatform) async {
        let store = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        let records = await store.dataRecords(ofTypes: types)
        let domainHints: [String] = platform == .instagram
            ? ["instagram", "facebook", "fbcdn", "meta"]
            : ["google", "youtube", "gstatic"]
        let matching = records.filter { rec in
            let name = rec.displayName.lowercased()
            return domainHints.contains { name.contains($0) }
        }
        if !matching.isEmpty {
            await store.removeData(ofTypes: types, for: matching)
        }
        if let wv = webViews[platform] {
            wv.load(URLRequest(url: platform.loginURL))
        }
    }

    func webView(for platform: SocialPlatform) -> WKWebView {
        if let existing = webViews[platform] {
            return existing
        }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.defaultWebpagePreferences.preferredContentMode = isDesktopMode(for: platform) ? .desktop : .mobile
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        config.allowsInlineMediaPlayback = true

        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        wv.navigationDelegate = self
        wv.uiDelegate = self
        wv.allowsBackForwardNavigationGestures = true
        wv.load(URLRequest(url: platform.loginURL))
        webViews[platform] = wv
        return wv
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        preferences: WKWebpagePreferences,
        decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void
    ) {
        if let platform = webViews.first(where: { $0.value === webView })?.key {
            preferences.preferredContentMode = isDesktopMode(for: platform) ? .desktop : .mobile
        }
        preferences.allowsContentJavaScript = true

        // Stay inside web flow: cancel app-handoff URL schemes (e.g. instagram://)
        if let scheme = navigationAction.request.url?.scheme?.lowercased(),
           !["http", "https", "about", "blob", "data"].contains(scheme) {
            decisionHandler(.cancel, preferences)
            return
        }
        decisionHandler(.allow, preferences)
    }

    // MARK: - WKUIDelegate (handles popup windows and JS alerts/confirms in auth flows)

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil || navigationAction.targetFrame?.isMainFrame == false {
            webView.load(navigationAction.request)
        }
        return nil
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        guard let presenter = Self.topViewController() else {
            completionHandler()
            return
        }
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        presenter.present(alert, animated: true)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        guard let presenter = Self.topViewController() else {
            completionHandler(true)
            return
        }
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Ləğv et", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        presenter.present(alert, animated: true)
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let root = scenes.flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController
        var current = root
        while let presented = current?.presentedViewController {
            current = presented
        }
        return current
    }

    private func loadURL(_ url: URL, in wv: WKWebView, timeout: TimeInterval = 25) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let key = ObjectIdentifier(wv)
            if let old = pendingNavigations.removeValue(forKey: key) {
                old.resume()
            }
            pendingNavigations[key] = continuation
            wv.load(URLRequest(url: url))

            Task { @MainActor [weak self, weak wv] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                guard let self, let wv else { return }
                let k = ObjectIdentifier(wv)
                if let cont = self.pendingNavigations.removeValue(forKey: k) {
                    cont.resume(throwing: SocialAutomationError.navigationTimeout)
                }
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let key = ObjectIdentifier(webView)
        if let cont = pendingNavigations.removeValue(forKey: key) {
            cont.resume()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        let key = ObjectIdentifier(webView)
        if let cont = pendingNavigations.removeValue(forKey: key) {
            cont.resume(throwing: error)
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let key = ObjectIdentifier(webView)
        if let cont = pendingNavigations.removeValue(forKey: key) {
            cont.resume(throwing: error)
        }
    }

    private func isAuthOrChallengeURL(_ url: URL?, platform: SocialPlatform) -> Bool {
        let lower = url?.absoluteString.lowercased() ?? ""
        switch platform {
        case .youtube:
            return lower.contains("accounts.google.com")
                || lower.contains("servicelogin")
                || lower.contains("/signin")
                || lower.contains("/challenge")
                || lower.contains("/sorry/")
        case .instagram:
            return lower.contains("/accounts/login")
                || lower.contains("/challenge/")
                || lower.contains("/checkpoint/")
                || lower.contains("/two_factor")
        }
    }

    private func ensureAuthenticated(_ wv: WKWebView, platform: SocialPlatform) async throws {
        if isAuthOrChallengeURL(wv.url, platform: platform) {
            throw SocialAutomationError.actionRequired(
                platform: platform,
                message: "\(platform.title) hesabına daxil olunmayıb və ya əlavə təhlükəsizlik təsdiqi (2FA / CAPTCHA) tələb olunur. Brauzer pəncərəsində yoxlamanı tamamlayın."
            )
        }
        if platform == .instagram {
            let loginForm = (try? await wv.evaluateJavaScript("Boolean(document.querySelector('input[name=\"username\"]'))") as? Bool) ?? false
            if loginForm {
                throw SocialAutomationError.actionRequired(
                    platform: platform,
                    message: "Instagram giriş səhifəsi açıldı. Əvvəlcə \"Daxil Ol\" pəncərəsində sessiyanı aktivləşdirin."
                )
            }
        }
    }

    func checkAuth(platform: SocialPlatform) async throws -> (connected: Bool, username: String?) {
        let wv = webView(for: platform)
        try await loadURL(platform.activityURL, in: wv)
        try? await Task.sleep(nanoseconds: 1_500_000_000)

        if isAuthOrChallengeURL(wv.url, platform: platform) {
            return (false, nil)
        }

        if platform == .instagram {
            let hasLogin = (try? await wv.evaluateJavaScript("Boolean(document.querySelector('input[name=\"username\"]'))") as? Bool) ?? false
            if hasLogin { return (false, nil) }
            let username = try? await wv.evaluateJavaScript("""
            (() => {
              const links = Array.from(document.querySelectorAll('a[href^="/"]'));
              for (const l of links) {
                if ((l.textContent || '').trim().toLowerCase() === 'profile') {
                  const m = (l.getAttribute('href') || '').match(/^\\/([^/?#]+)\\/?$/);
                  if (m) return m[1];
                }
              }
              return null;
            })()
            """) as? String
            return (true, username)
        } else {
            let label = try? await wv.evaluateJavaScript("""
            (() => {
              const btn = document.querySelector('a[aria-label*="Google Account:"], button[aria-label*="Google Account:"]');
              return btn ? btn.getAttribute('aria-label') : null;
            })()
            """) as? String
            let username = label.map { $0.replacingOccurrences(of: "Google Account:", with: "").trimmingCharacters(in: .whitespaces) }
            return (true, username)
        }
    }

    func syncComments(platform: SocialPlatform, maxLimit: Int = 300) async throws -> [CommentUpsertInput] {
        let wv = webView(for: platform)
        attachOffscreenIfNeeded(wv)
        try await loadURL(platform.activityURL, in: wv)
        try? await Task.sleep(nanoseconds: platform == .instagram ? 3_500_000_000 : 2_000_000_000)
        try await ensureAuthenticated(wv, platform: platform)

        var collected: [String: CommentUpsertInput] = [:]
        var stagnantRounds = 0

        let jsScript = platform == .youtube ? youtubeExtractJS : instagramExtractJS
        let maxRounds = max(16, min(140, maxLimit / 5))

        for _ in 0..<maxRounds where collected.count < maxLimit {
            try await ensureAuthenticated(wv, platform: platform)
            let before = collected.count

            if let rows = try? await wv.evaluateJavaScript(jsScript) as? [[String: String]] {
                for row in rows {
                    guard let text = row["text"]?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !text.isEmpty else { continue }

                    if platform == .youtube {
                        let url = row["targetUrl"] ?? ""
                        let lc = URLComponents(string: url)?.queryItems?.first(where: { $0.name == "lc" })?.value
                        let externalId = lc ?? ("yt_hash_" + hash16("\(url)|\(text)"))
                        if collected[externalId] == nil {
                            collected[externalId] = CommentUpsertInput(
                                platform: .youtube,
                                externalId: externalId,
                                commentText: text,
                                targetTitle: row["targetTitle"] ?? "YouTube video",
                                targetUrl: url.isEmpty ? nil : url,
                                commentedAt: AzDateFormatter.parseISO(row["dateText"]),
                                source: .liveSync
                            )
                        }
                    } else {
                        let owner = row["owner"].flatMap { $0.isEmpty ? nil : $0 }
                        let dateText = row["dateText"] ?? ""
                        let commentedAt = parseRelativeAge(dateText) ?? AzDateFormatter.parseISO(dateText)
                        let postUrl = row["targetUrl"].flatMap { $0.isEmpty ? nil : $0 }
                        let externalId = "ig_" + hash16("\(owner ?? "")|\(dateText)|\(text)")
                        if collected[externalId] == nil {
                            collected[externalId] = CommentUpsertInput(
                                platform: .instagram,
                                externalId: externalId,
                                commentText: text,
                                targetTitle: owner.map { "@\($0) postu" } ?? "Instagram şərhi",
                                targetAuthor: owner,
                                targetUrl: postUrl ?? owner.map { "https://www.instagram.com/\($0)/" } ?? platform.activityURL.absoluteString,
                                commentedAt: commentedAt,
                                source: .liveSync
                            )
                        }
                    }
                    if collected.count >= maxLimit { break }
                }
            }

            if collected.count == before {
                stagnantRounds += 1
                if stagnantRounds >= 4 { break }
            } else {
                stagnantRounds = 0
            }

            _ = try? await wv.evaluateJavaScript("""
            (() => {
              window.scrollBy(0, 1200);
              const scrollables = Array.from(document.querySelectorAll('main, [role="main"], div')).filter(
                el => el.scrollHeight > el.clientHeight + 200 && getComputedStyle(el).overflowY !== 'visible'
              );
              for (const el of scrollables.slice(0, 3)) {
                el.scrollTop += 1200;
              }
            })()
            """)
            try? await Task.sleep(nanoseconds: 1_250_000_000)
        }
        return Array(collected.values)
    }

    func deleteComment(_ item: CommentItem, youtubeToken: String?) async throws {
        // Official YouTube Data API v3 delete when token is present in Keychain
        if item.platform == .youtube,
           let youtubeToken,
           !youtubeToken.isEmpty,
           !item.externalId.hasPrefix("yt_hash_"),
           !item.externalId.hasPrefix("demo_") {
            let encoded = item.externalId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? item.externalId
            guard let url = URL(string: "https://www.googleapis.com/youtube/v3/comments?id=\(encoded)") else {
                throw SocialAutomationError.apiError("Yanlış YouTube API ünvanı.")
            }
            var request = URLRequest(url: url)
            request.httpMethod = "DELETE"
            request.setValue("Bearer \(youtubeToken)", forHTTPHeaderField: "Authorization")

            let (data, response) = try await URLSession.shared.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if (200...299).contains(code) {
                return
            }
            // If optional token is invalid/expired (401/403), fall back automatically to WKWebView session
            if code != 401 && code != 403 {
                let body = String(data: data, encoding: .utf8) ?? ""
                throw SocialAutomationError.apiError("YouTube API xətası (HTTP \(code)): \(String(body.prefix(140)))")
            }
        }

        // On-device WKWebView session path
        let wv = webView(for: item.platform)
        attachOffscreenIfNeeded(wv)
        try await loadURL(item.platform.activityURL, in: wv)
        try? await Task.sleep(nanoseconds: 2_500_000_000)
        try await ensureAuthenticated(wv, platform: item.platform)

        let rawCleanText = item.commentText
            .components(separatedBy: "Commented on ")
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? item.commentText
        let escapedNeedle = jsonStringLiteral(String(rawCleanText.prefix(50)).lowercased())
        let lcCandidate = extractLCParam(item.targetUrl)
            ?? ((!item.externalId.hasPrefix("yt_hash_") && !item.externalId.hasPrefix("demo_")) ? item.externalId : "")
        let escapedLC = jsonStringLiteral(lcCandidate)

        if item.platform == .youtube {
            let findAndClickJS = """
            (() => {
              const needle = \(escapedNeedle);
              const lc = \(escapedLC);
              const fireClick = (el) => {
                el.scrollIntoView({ block: 'center' });
                for (const ev of ['pointerdown', 'mousedown', 'pointerup', 'mouseup', 'click']) {
                  el.dispatchEvent(new MouseEvent(ev, { bubbles: true, cancelable: true, view: window }));
                }
                el.click();
              };

              // Prefer single-item delete buttons only (exclude group/page "Delete" buttons)
              const btns = Array.from(document.querySelectorAll(
                'button[aria-label^="Delete activity item"], button[aria-label*="Delete activity item"], button[aria-label*="Delete item"], button[aria-label*="Sil"]'
              ));
              for (const btn of btns) {
                const label = (btn.getAttribute('aria-label') || '').toLowerCase();
                if (label.includes('delete all') || label === 'delete' || label.includes('delete activity by')) continue;

                let card = btn.parentElement;
                let depth = 0;
                while (card && depth < 7) {
                  const links = card.querySelectorAll('a[href*="youtube.com/watch"]');
                  if (links.length === 1) break;
                  if (links.length > 1) { card = null; break; }
                  card = card.parentElement;
                  depth += 1;
                }
                if (!card) continue;

                const link = card.querySelector('a[href*="youtube.com/watch"]');
                const text = (card.innerText || '').replace(/\\s+/g, ' ').trim().toLowerCase();
                if ((lc && link && link.href.includes('lc=' + lc)) || (needle && text.includes(needle))) {
                  fireClick(btn);
                  return true;
                }
              }
              return false;
            })()
            """

            let stillPresentJS = """
            (() => {
              const needle = \(escapedNeedle);
              const lc = \(escapedLC);
              const links = Array.from(document.querySelectorAll('a[href*="youtube.com/watch"]'));
              for (const link of links) {
                if (lc && link.href.includes('lc=' + lc)) return true;
                let card = link.parentElement;
                for (let d = 0; d < 6 && card; d += 1) {
                  if (card.querySelectorAll('a[href*="youtube.com/watch"]').length > 1) break;
                  const txt = (card.innerText || '').replace(/\\s+/g, ' ').trim().toLowerCase();
                  if (needle && needle.length >= 6 && txt.includes(needle)) return true;
                  card = card.parentElement;
                }
              }
              return false;
            })()
            """

            var clicked = false
            for _ in 0..<8 {
                try await ensureAuthenticated(wv, platform: .youtube)
                if ((try? await wv.evaluateJavaScript(findAndClickJS) as? Bool) ?? false) {
                    clicked = true
                    break
                }
                _ = try? await wv.evaluateJavaScript("window.scrollBy(0, 900);")
                try? await Task.sleep(nanoseconds: 1_200_000_000)
            }
            guard clicked else {
                throw SocialAutomationError.itemNotFound("Şərh YouTube My Activity səhifəsində tapılmadı.")
            }

            // Handle any Google My Activity confirmation dialog ("Delete" / "Got it" / "Sil")
            for _ in 0..<2 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                _ = try? await wv.evaluateJavaScript("""
                (() => {
                  const dialogs = Array.from(document.querySelectorAll('[role="dialog"], [role="alertdialog"], [aria-modal="true"]'));
                  for (const dlg of dialogs) {
                    const style = getComputedStyle(dlg);
                    if (style.display === 'none' || style.visibility === 'hidden') continue;
                    const btns = Array.from(dlg.querySelectorAll('button'));
                    const confirm = btns.find(b => /^(delete|got it|ok|sil|anladım)$/i.test((b.innerText || '').trim()));
                    if (confirm) {
                      for (const ev of ['pointerdown', 'mousedown', 'pointerup', 'mouseup', 'click']) {
                        confirm.dispatchEvent(new MouseEvent(ev, { bubbles: true, cancelable: true, view: window }));
                      }
                      confirm.click();
                      return true;
                    }
                  }
                  return false;
                })()
                """)
            }

            // Mandatory verification: reload My Activity and verify the comment actually disappeared
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            try await loadURL(item.platform.activityURL, in: wv)
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            let stillThere = (try? await wv.evaluateJavaScript(stillPresentJS) as? Bool) ?? false
            if stillThere {
                throw SocialAutomationError.apiError(
                    "YouTube şərhi silinmədi (My Activity səhifəsində hələ də qalır). Zəhmət olmasa \"Hesablar → YouTube → Daxil Ol\" bölməsində sessiyanı yoxlayın."
                )
            }
        } else {
            _ = try? await wv.evaluateJavaScript("""
            (() => {
              const el = Array.from(document.querySelectorAll('button, span')).find(e => (e.innerText || '').trim() === 'Select');
              if (el) el.click();
            })()
            """)
            try? await Task.sleep(nanoseconds: 700_000_000)
            let clickJS = """
            (() => {
              const needle = \(escapedNeedle);
              const items = Array.from(document.querySelectorAll('div[role="button"], label, [role="checkbox"], main div'));
              for (const el of items) {
                const txt = (el.innerText || '').replace(/\\s+/g, ' ').trim().toLowerCase();
                if (txt.length >= needle.length && txt.length < needle.length + 220 && txt.includes(needle)) {
                  el.scrollIntoView({ block: 'center' });
                  el.click();
                  return true;
                }
              }
              return false;
            })()
            """
            let matched = (try? await wv.evaluateJavaScript(clickJS) as? Bool) ?? false
            guard matched else {
                throw SocialAutomationError.itemNotFound("Şərh Instagram \"Your Activity\" səhifəsində tapılmadı.")
            }
            try? await Task.sleep(nanoseconds: 700_000_000)
            _ = try? await wv.evaluateJavaScript("""
            (() => {
              const dels = Array.from(document.querySelectorAll('button, span')).filter(e => /delete/i.test((e.innerText || '').trim()));
              if (dels.length) dels[dels.length - 1].click();
            })()
            """)
            try? await Task.sleep(nanoseconds: 700_000_000)
            let confirmed = (try? await wv.evaluateJavaScript("""
            (() => {
              const dlgBtn = Array.from(document.querySelectorAll('[role="dialog"] button')).find(b => /delete/i.test(b.innerText || ''));
              if (dlgBtn) { dlgBtn.click(); return true; }
              return false;
            })()
            """) as? Bool) ?? false
            if !confirmed {
                throw SocialAutomationError.itemNotFound("Instagram silmə təsdiq dialoqu açılmadı.")
            }
            try? await Task.sleep(nanoseconds: 1_200_000_000)
        }
    }

    private func hash16(_ input: String) -> String {
        let digest = Insecure.SHA1.hash(data: Data(input.utf8))
        return String(digest.map { String(format: "%02x", $0) }.joined().prefix(16))
    }

    private func extractLCParam(_ urlString: String?) -> String? {
        guard let urlString, let comps = URLComponents(string: urlString) else { return nil }
        return comps.queryItems?.first(where: { $0.name == "lc" })?.value
    }

    private func jsonStringLiteral(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value]),
              let arr = String(data: data, encoding: .utf8),
              arr.count >= 2 else {
            return "\"\""
        }
        return String(arr.dropFirst().dropLast())
    }

    private var youtubeExtractJS: String {
        """
        (() => {
          const out = [];
          const dateRe = /^(Today|Yesterday|(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\\s+\\d{1,2}(?:,\\s*20\\d{2})?)$/i;
          const findSectionDate = (node) => {
            let cur = node;
            for (let up = 0; up < 7 && cur; up += 1) {
              let sib = cur.previousElementSibling;
              let checks = 0;
              while (sib && checks < 6) {
                const heading = (sib.innerText || '').split('\\n').map(s => s.trim()).find(s => dateRe.test(s));
                if (heading) return heading;
                sib = sib.previousElementSibling;
                checks += 1;
              }
              cur = cur.parentElement;
            }
            return '';
          };
          const btns = Array.from(document.querySelectorAll('button[aria-label*="Delete"]'));
          for (const btn of btns) {
            let card = btn.parentElement;
            let depth = 0;
            while (card && depth < 8) {
              if (card.querySelector('a[href*="youtube.com/watch"]')) break;
              card = card.parentElement;
              depth += 1;
            }
            if (!card) continue;
            const link = card.querySelector('a[href*="youtube.com/watch"]');
            if (!link) continue;
            const lines = (card.innerText || '').split('\\n').map(l => l.trim()).filter(Boolean);
            const dateLine = lines.find(l => dateRe.test(l)) || findSectionDate(card);
            const linkTitle = (link.innerText || '').trim();
            const textLines = lines.filter(l =>
              l !== 'YouTube' &&
              l !== 'Details' &&
              l !== 'Delete' &&
              l !== dateLine &&
              l !== linkTitle &&
              !/^Commented on\\b/i.test(l) &&
              !/•\\s*Details$/i.test(l) &&
              !/^\\d{1,2}:\\d{2}(:\\d{2})?(\\s*[AP]M)?$/i.test(l)
            );
            let text = textLines.join(' ').trim();
            const commentedIdx = text.indexOf('Commented on ');
            if (commentedIdx > 0) {
              text = text.slice(0, commentedIdx).trim();
            }
            text = text.replace(/\\s+\\d{1,2}:\\d{2}\\s*[AP]M\\s*•\\s*Details.*$/i, '').trim();
            if (!text) continue;
            out.push({ text, targetTitle: linkTitle || 'YouTube video', targetUrl: link.href, dateText: dateLine });
          }
          return out;
        })()
        """
    }

    private func parseRelativeAge(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard trimmed.count >= 2, let unit = trimmed.last,
              let value = Double(trimmed.dropLast().trimmingCharacters(in: .whitespaces)) else {
            return nil
        }
        let seconds: TimeInterval
        switch unit {
        case "s": seconds = value
        case "m": seconds = value * 60
        case "h": seconds = value * 3600
        case "d": seconds = value * 86_400
        case "w": seconds = value * 7 * 86_400
        case "y": seconds = value * 365 * 86_400
        default: return nil
        }
        return Date().addingTimeInterval(-seconds)
    }

    private var instagramExtractJS: String {
        """
        (() => {
          const out = [];
          const seen = new Set();
          const timeRe = /^\\d+\\s*[smhdwy]$/i;
          const userRe = /^[a-z0-9._]{2,30}$/i;
          const noiseSet = new Set([
            'select', 'delete', 'cancel', 'comments', 'your activity',
            'interactions', 'sort & filter', 'newest to oldest', 'oldest to newest',
            'reply', 'like', 'see more', 'more', 'all dates', 'all authors'
          ]);

          const els = Array.from(document.querySelectorAll('div[role="button"], article, main section > div > div > div, main div'));
          for (const el of els) {
            const raw = (el.innerText || '').trim();
            if (!raw || raw.length < 3 || raw.length > 700) continue;
            const lines = raw.split('\\n').map(l => l.trim()).filter(Boolean);
            if (lines.length < 2 || lines.length > 10) continue;

            const timeLines = lines.filter(l => timeRe.test(l));
            if (timeLines.length !== 1) continue;

            const dateText = timeLines[timeLines.length - 1];
            const contentLines = lines.filter(l => !timeRe.test(l) && !noiseSet.has(l.toLowerCase()));
            if (contentLines.length === 0) continue;

            let owner = '';
            let text = '';

            if (contentLines.length >= 2 && userRe.test(contentLines[0])) {
              owner = contentLines[0];
              text = contentLines.slice(1).join(' ').trim();
            } else {
              let full = contentLines.join(' ').trim();
              const parts = full.split(/\\s+/);
              if (parts.length >= 2 && userRe.test(parts[0]) && parts[0].includes('_') || (parts.length >= 2 && userRe.test(parts[0]) && parts[0].includes('.'))) {
                owner = parts[0];
                text = parts.slice(1).join(' ').trim();
              } else {
                text = full;
              }
            }

            if (!text || timeRe.test(text) || noiseSet.has(text.toLowerCase())) continue;

            const postLink = el.querySelector('a[href*="/p/"], a[href*="/reel/"]')
              || el.parentElement?.querySelector('a[href*="/p/"], a[href*="/reel/"]');
            const targetUrl = postLink ? postLink.href : '';

            const key = dateText + '|' + text;
            if (seen.has(key)) continue;
            seen.add(key);

            out.push({ text, owner, dateText, targetUrl });
          }
          return out;
        })()
        """
    }
}
