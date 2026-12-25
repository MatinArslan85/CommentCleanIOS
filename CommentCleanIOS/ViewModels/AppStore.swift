import Foundation
import Observation

@MainActor
@Observable
final class AppStore {
    let db: CommentDatabase
    let automator: SocialWebAutomator

    // Published app data
    var comments: [CommentItem] = []
    var stats = DashboardStats()
    var accounts: [AccountState] = []
    var backups: [BackupEntry] = []

    // Filters
    var searchQuery = ""
    var platformFilter: SocialPlatform? = nil
    var statusFilter: CommentStatus? = nil
    var riskOnly = false
    var keywordsText = ""
    var sortOldestFirst = false
    var dateRangePreset: DateRangePreset = .all
    var customFromDate: Date = Calendar.current.date(byAdding: .year, value: -1, to: Date()) ?? Date()
    var customToDate: Date = Date()
    var syncMaxLimit: Int = 300

    // Selection & UI overlays
    var selectedIds: Set<String> = []
    var showImportPicker = false
    var confirmQueueIds: [String]? = nil
    var activeLoginPlatform: SocialPlatform? = nil
    var syncingPlatform: SocialPlatform? = nil
    var toast: (text: String, isError: Bool)? = nil

    // Queue state
    var queueSettings = QueueSettings()
    var queueState: QueueRunState = .idle
    var pauseReason: String? = nil
    var pausedPlatform: SocialPlatform? = nil
    var processedInRun = 0
    var failedInRun = 0
    var logs: [QueueLogItem] = []
    private var workerTask: Task<Void, Never>?

    init(db: CommentDatabase = CommentDatabase(), automator: SocialWebAutomator? = nil) {
        self.db = db
        self.automator = automator ?? SocialWebAutomator()

        // Restore saved Dry-Run / Live preference so Cmd+R rebuilds never reset Live mode
        if UserDefaults.standard.object(forKey: "commentclean.dryRun") != nil {
            self.queueSettings.dryRun = UserDefaults.standard.bool(forKey: "commentclean.dryRun")
        }

        // Sync Keychain status flag for YouTube API token
        let hasToken = KeychainHelper.loadToken(for: "youtube") != nil
        db.setAccountHasToken(platform: .youtube, hasToken: hasToken)
        db.purgeStaleInstagramTimestampRows()

        // Optional launch flag for immediate preview/simulator inspection
        if CommandLine.arguments.contains("--seed-demo") && db.getStats().total == 0 {
            db.seedDemoComments()
        }

        refreshAll()
    }

    var parsedKeywords: [String] {
        keywordsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    var selectableComments: [CommentItem] {
        comments.filter(\.canSelectForDeletion)
    }

    var queuedCount: Int {
        stats.queued + stats.deleting
    }

    func refreshAll() {
        stats = db.getStats()
        accounts = db.listAccounts()
        backups = db.listBackups()
        applyFilters()
    }

    var activeDateBounds: (from: Date?, to: Date?) {
        let now = Date()
        let cal = Calendar.current
        switch dateRangePreset {
        case .all:
            return (nil, nil)
        case .last7Days:
            return (cal.date(byAdding: .day, value: -7, to: now), now)
        case .last30Days:
            return (cal.date(byAdding: .day, value: -30, to: now), now)
        case .last6Months:
            return (cal.date(byAdding: .month, value: -6, to: now), now)
        case .last1Year:
            return (cal.date(byAdding: .year, value: -1, to: now), now)
        case .olderThan1Year:
            return (nil, cal.date(byAdding: .year, value: -1, to: now))
        case .custom:
            let start = cal.startOfDay(for: min(customFromDate, customToDate))
            let endBase = cal.startOfDay(for: max(customFromDate, customToDate))
            let end = cal.date(byAdding: DateComponents(day: 1, second: -1), to: endBase) ?? endBase
            return (start, end)
        }
    }

    var hasActiveAdvancedFilters: Bool {
        statusFilter != nil || dateRangePreset != .all || !keywordsText.trimmingCharacters(in: .whitespaces).isEmpty || riskOnly
    }

    func resetFilters() {
        platformFilter = nil
        statusFilter = nil
        riskOnly = false
        searchQuery = ""
        keywordsText = ""
        dateRangePreset = .all
        sortOldestFirst = false
        applyFilters()
    }

    func applyFilters() {
        let bounds = activeDateBounds
        comments = db.listComments(
            platform: platformFilter,
            status: statusFilter,
            query: searchQuery,
            riskOnly: riskOnly,
            keywords: parsedKeywords,
            fromDate: bounds.from,
            toDate: bounds.to,
            sortOldestFirst: sortOldestFirst
        )
        let visible = Set(comments.map(\.id))
        selectedIds = selectedIds.intersection(visible)
    }

    func showToast(_ text: String, isError: Bool = false) {
        toast = (text, isError)
        let currentText = text
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_600_000_000)
            if self?.toast?.text == currentText {
                self?.toast = nil
            }
        }
    }

    func seedDemo() {
        db.seedDemoComments()
        refreshAll()
        showToast("14 nümunə şərh yükləndi.")
    }

    func clearDemo() {
        let count = db.clearDemoComments()
        selectedIds.removeAll()
        refreshAll()
        showToast("\(count) demo şərh təmizləndi.")
    }

    func toggleDryRun() {
        queueSettings.dryRun.toggle()
        UserDefaults.standard.set(queueSettings.dryRun, forKey: "commentclean.dryRun")
        pushLog(.info, "Rejim dəyişdirildi: \(queueSettings.dryRun ? "Simulyasiya (Dry-Run)" : "Canlı Silmə").")
        showToast(queueSettings.dryRun ? "Simulyasiya (Dry-Run) aktivdir." : "Diqqət: Canlı Silmə aktivdir.")
    }

    func toggleSelect(_ id: String) {
        if selectedIds.contains(id) {
            selectedIds.remove(id)
        } else {
            selectedIds.insert(id)
        }
    }

    func toggleSelectAll() {
        let ids = Set(selectableComments.map(\.id))
        if !ids.isEmpty && selectedIds == ids {
            selectedIds.removeAll()
        } else {
            selectedIds = ids
        }
    }

    func importFile(from url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        do {
            let content = try String(contentsOf: url, encoding: .utf8)
            let name = url.lastPathComponent
            let lower = name.lowercased()
            let isYouTube = lower.hasSuffix(".csv")
                || content.prefix(400).lowercased().contains("comment id")

            let saved: (inserted: Int, updated: Int)
            let platformName: String
            if isYouTube {
                let parsed = try YouTubeTakeoutParser.parse(filename: name, content: content)
                saved = db.upsertComments(parsed.items)
                platformName = "YouTube"
            } else {
                let parsed = try InstagramExportParser.parse(jsonString: content)
                saved = db.upsertComments(parsed.items)
                platformName = "Instagram"
            }
            refreshAll()
            showToast("\(platformName): \(saved.inserted) yeni, \(saved.updated) yenilənən şərh əlavə edildi.")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func enqueueAndStart(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        let added = db.enqueueComments(ids)
        selectedIds.removeAll()
        refreshAll()
        if added > 0 {
            startQueue()
        }
    }

    func restoreComment(_ id: String) {
        if db.restoreComment(id: id) {
            refreshAll()
            showToast("Şərh aktiv siyahıya qaytarıldı.")
        }
    }

    func clearQueue() {
        let cleared = db.clearQueue()
        if queueState != .running {
            pauseReason = nil
            pausedPlatform = nil
        }
        refreshAll()
        pushLog(.info, "Növbə təmizləndi (\(cleared) şərh).")
    }

    func startQueue() {
        guard queueState != .running else { return }
        let queued = db.getQueuedComments()
        guard !queued.isEmpty else {
            queueState = .idle
            pauseReason = nil
            pushLog(.warn, "Növbədə şərh yoxdur.")
            return
        }

        queueState = .running
        pauseReason = nil
        pausedPlatform = nil
        processedInRun = 0
        failedInRun = 0
        pushLog(.info, "Növbə başladı (\(queued.count) şərh · \(queueSettings.dryRun ? "Simulyasiya" : "Canlı")).")

        workerTask = Task { @MainActor [weak self] in
            await self?.runQueueLoop()
        }
    }

    func pauseQueue(reason: String = "İstifadəçi tərəfindən dayandırıldı.") {
        queueState = .paused
        pauseReason = reason
        workerTask?.cancel()
        workerTask = nil
        pushLog(.warn, reason)
    }

    private func runQueueLoop() async {
        while queueState == .running && !Task.isCancelled {
            let queued = db.getQueuedComments()
            guard let item = queued.first else {
                queueState = .idle
                pauseReason = nil
                pushLog(.success, "Növbədəki bütün şərhlər tamamlandı.")
                break
            }

            db.markCommentDeleting(id: item.id)
            refreshAll()

            do {
                if queueSettings.dryRun {
                    try await Task.sleep(nanoseconds: 600_000_000)
                    db.recordBackupAndMarkDeleted(id: item.id, mode: .dryRun)
                    processedInRun += 1
                    pushLog(.success, "[Simulyasiya] Arxivləndi: \"\(String(item.commentText.prefix(40)))\"")
                } else {
                    let ytToken = item.platform == .youtube ? KeychainHelper.loadToken(for: "youtube") : nil
                    try await automator.deleteComment(item, youtubeToken: ytToken)
                    db.recordBackupAndMarkDeleted(id: item.id, mode: .live)
                    processedInRun += 1
                    pushLog(.success, "[Canlı] Silindi (\(item.platform.title)): \"\(String(item.commentText.prefix(38)))\"")
                }
            } catch is CancellationError {
                db.requeueComment(id: item.id, reason: nil)
                break
            } catch let autoErr as SocialAutomationError {
                if case .actionRequired(let platform, let message) = autoErr {
                    db.requeueComment(id: item.id, reason: message)
                    queueState = .paused
                    pauseReason = message
                    pausedPlatform = platform
                    pushLog(.warn, "Təsdiq tələb olunur: \(message)")
                    refreshAll()
                    break
                } else {
                    db.markCommentFailed(id: item.id, error: autoErr.localizedDescription)
                    failedInRun += 1
                    pushLog(.error, "Xəta (\(item.platform.title)): \(autoErr.localizedDescription)")
                }
            } catch {
                db.markCommentFailed(id: item.id, error: error.localizedDescription)
                failedInRun += 1
                pushLog(.error, "Xəta (\(item.platform.title)): \(error.localizedDescription)")
            }

            refreshAll()

            if !queueSettings.dryRun && queueState == .running && !db.getQueuedComments().isEmpty {
                if processedInRun > 0 && processedInRun % max(5, queueSettings.batchPauseEvery) == 0 {
                    pushLog(.info, "Rate-limit qoruması: 15 saniyəlik fasilə...")
                    try? await Task.sleep(nanoseconds: 15_000_000_000)
                } else {
                    let low = min(queueSettings.minDelayMs, queueSettings.maxDelayMs)
                    let high = max(queueSettings.minDelayMs, queueSettings.maxDelayMs)
                    let delayMs = Int.random(in: low...high)
                    try? await Task.sleep(nanoseconds: UInt64(delayMs) * 1_000_000)
                }
            }
        }
        workerTask = nil
    }

    func verifyAccount(_ platform: SocialPlatform) async {
        do {
            let check = try await automator.checkAuth(platform: platform)
            db.setAccountStatus(
                platform: platform,
                status: check.connected ? .connected : .disconnected,
                username: check.username
            )
            refreshAll()
            showToast(
                check.connected
                    ? "\(platform.title) sessiyası aktivdir."
                    : "\(platform.title) girişi tapılmadı. Daxil Ol pəncərəsini açın.",
                isError: !check.connected
            )
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func syncAccount(_ platform: SocialPlatform) async {
        syncingPlatform = platform
        db.setAccountStatus(platform: platform, status: .syncing)
        refreshAll()
        defer { syncingPlatform = nil }

        do {
            let items = try await automator.syncComments(platform: platform, maxLimit: syncMaxLimit)
            if platform == .instagram {
                db.purgeStaleInstagramTimestampRows()
            }
            let saved = db.upsertComments(items)
            db.setAccountLastSynced(platform: platform)
            refreshAll()
            showToast("\(platform.title): \(saved.inserted) yeni, \(saved.updated) yenilənən şərh tapıldı.")
        } catch let err as SocialAutomationError {
            if case .actionRequired(let p, _) = err {
                db.setAccountStatus(platform: p, status: .loginOpen)
                activeLoginPlatform = p
            } else {
                db.setAccountStatus(platform: platform, status: .disconnected)
            }
            refreshAll()
            showToast(err.localizedDescription, isError: true)
        } catch {
            db.setAccountStatus(platform: platform, status: .disconnected)
            refreshAll()
            showToast(error.localizedDescription, isError: true)
        }
    }

    func saveYouTubeToken(_ token: String) {
        let ok = KeychainHelper.saveToken(token, for: "youtube")
        let hasToken = KeychainHelper.loadToken(for: "youtube") != nil
        db.setAccountHasToken(platform: .youtube, hasToken: hasToken)
        refreshAll()
        showToast(ok ? (hasToken ? "YouTube API token Keychain-də saxlandı." : "Token silindi.") : "Token saxlana bilmədi.", isError: !ok)
    }

    func backupExportURL(csv: Bool) -> URL {
        let filename = csv ? "commentclean-backups.csv" : "commentclean-backups.json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        if csv {
            try? db.exportBackupsCSV().write(to: url, atomically: true, encoding: .utf8)
        } else {
            try? db.exportBackupsJSON().write(to: url, options: .atomic)
        }
        return url
    }

    private func pushLog(_ level: QueueLogItem.Level, _ message: String) {
        logs.insert(QueueLogItem(time: Date(), level: level, message: message), at: 0)
        if logs.count > 60 {
            logs.removeLast(logs.count - 60)
        }
    }
}
