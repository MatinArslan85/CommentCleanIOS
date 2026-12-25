import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

final class CommentDatabase {
    private var db: OpaquePointer?
    let dbPath: String

    static func defaultDatabaseURL() -> URL {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        let dir = appSupport.appendingPathComponent("CommentClean", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("commentclean.sqlite")
    }

    init(dbPath: String = CommentDatabase.defaultDatabaseURL().path) {
        self.dbPath = dbPath
        if sqlite3_open(dbPath, &db) != SQLITE_OK {
            fatalError("SQLite bazası açıla bilmədi: \(dbPath)")
        }
        exec("PRAGMA journal_mode = WAL;")
        exec("PRAGMA foreign_keys = ON;")
        migrate()
        seedAccounts()
        // Reset stale 'deleting' statuses left by an interrupted session
        exec("UPDATE comments SET status = 'queued' WHERE status = 'deleting';")
    }

    deinit {
        if let db {
            sqlite3_close(db)
        }
    }

    private func exec(_ sql: String) {
        sqlite3_exec(db, sql, nil, nil, nil)
    }

    private func bindText(_ stmt: OpaquePointer?, index: Int32, value: String?) {
        if let value {
            sqlite3_bind_text(stmt, index, (value as NSString).utf8String, -1, SQLITE_TRANSIENT)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func columnText(_ stmt: OpaquePointer?, index: Int32) -> String? {
        guard let cStr = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: cStr)
    }

    private func migrate() {
        exec("""
        CREATE TABLE IF NOT EXISTS accounts (
          platform TEXT PRIMARY KEY,
          status TEXT NOT NULL DEFAULT 'disconnected',
          username TEXT,
          has_api_token INTEGER NOT NULL DEFAULT 0,
          last_synced_at TEXT,
          updated_at TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS comments (
          id TEXT PRIMARY KEY,
          platform TEXT NOT NULL,
          external_id TEXT NOT NULL,
          comment_text TEXT NOT NULL,
          target_title TEXT,
          target_author TEXT,
          target_url TEXT,
          commented_at TEXT,
          source TEXT NOT NULL,
          status TEXT NOT NULL DEFAULT 'active',
          error_message TEXT,
          is_demo INTEGER NOT NULL DEFAULT 0,
          raw_json TEXT,
          created_at TEXT NOT NULL,
          deleted_at TEXT,
          UNIQUE(platform, external_id)
        );

        CREATE INDEX IF NOT EXISTS idx_comments_platform ON comments(platform);
        CREATE INDEX IF NOT EXISTS idx_comments_status ON comments(status);

        CREATE TABLE IF NOT EXISTS backups (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          comment_id TEXT NOT NULL,
          platform TEXT NOT NULL,
          external_id TEXT,
          comment_text TEXT NOT NULL,
          target_title TEXT,
          target_url TEXT,
          commented_at TEXT,
          delete_mode TEXT NOT NULL,
          backed_up_at TEXT NOT NULL
        );
        """)
    }

    private func seedAccounts() {
        let now = AzDateFormatter.isoString(Date())
        let sql = "INSERT OR IGNORE INTO accounts (platform, status, has_api_token, updated_at) VALUES (?, 'disconnected', 0, ?);"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }

        for platform in SocialPlatform.allCases {
            sqlite3_reset(stmt)
            bindText(stmt, index: 1, value: platform.rawValue)
            bindText(stmt, index: 2, value: now)
            sqlite3_step(stmt)
        }
    }

    @discardableResult
    func upsertComments(_ items: [CommentUpsertInput]) -> (inserted: Int, updated: Int) {
        var inserted = 0
        var updated = 0
        let now = AzDateFormatter.isoString(Date())

        let checkSQL = "SELECT id FROM comments WHERE platform = ? AND external_id = ? LIMIT 1;"
        let insertSQL = """
        INSERT INTO comments (
          id, platform, external_id, comment_text, target_title, target_author,
          target_url, commented_at, source, status, is_demo, raw_json, created_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'active', ?, ?, ?);
        """
        let updateSQL = """
        UPDATE comments
        SET comment_text = ?,
            target_title = COALESCE(?, target_title),
            target_author = COALESCE(?, target_author),
            target_url = COALESCE(?, target_url),
            commented_at = COALESCE(?, commented_at),
            raw_json = COALESCE(?, raw_json)
        WHERE platform = ? AND external_id = ?;
        """

        var checkStmt: OpaquePointer?
        var insertStmt: OpaquePointer?
        var updateStmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, checkSQL, -1, &checkStmt, nil) == SQLITE_OK,
              sqlite3_prepare_v2(db, insertSQL, -1, &insertStmt, nil) == SQLITE_OK,
              sqlite3_prepare_v2(db, updateSQL, -1, &updateStmt, nil) == SQLITE_OK else {
            sqlite3_finalize(checkStmt)
            sqlite3_finalize(insertStmt)
            sqlite3_finalize(updateStmt)
            return (0, 0)
        }
        defer {
            sqlite3_finalize(checkStmt)
            sqlite3_finalize(insertStmt)
            sqlite3_finalize(updateStmt)
        }

        exec("BEGIN TRANSACTION;")
        for item in items {
            let trimmed = item.commentText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let isoDate = item.commentedAt.map { AzDateFormatter.isoString($0) }

            sqlite3_reset(checkStmt)
            sqlite3_clear_bindings(checkStmt)
            bindText(checkStmt, index: 1, value: item.platform.rawValue)
            bindText(checkStmt, index: 2, value: item.externalId)
            let exists = sqlite3_step(checkStmt) == SQLITE_ROW

            if !exists {
                sqlite3_reset(insertStmt)
                sqlite3_clear_bindings(insertStmt)
                bindText(insertStmt, index: 1, value: UUID().uuidString)
                bindText(insertStmt, index: 2, value: item.platform.rawValue)
                bindText(insertStmt, index: 3, value: item.externalId)
                bindText(insertStmt, index: 4, value: trimmed)
                bindText(insertStmt, index: 5, value: item.targetTitle)
                bindText(insertStmt, index: 6, value: item.targetAuthor)
                bindText(insertStmt, index: 7, value: item.targetUrl)
                bindText(insertStmt, index: 8, value: isoDate)
                bindText(insertStmt, index: 9, value: item.source.rawValue)
                sqlite3_bind_int(insertStmt, 10, item.isDemo ? 1 : 0)
                bindText(insertStmt, index: 11, value: item.rawJson)
                bindText(insertStmt, index: 12, value: now)
                if sqlite3_step(insertStmt) == SQLITE_DONE {
                    inserted += 1
                }
            } else {
                // Keep existing 'deleted' status intact when re-importing archives
                sqlite3_reset(updateStmt)
                sqlite3_clear_bindings(updateStmt)
                bindText(updateStmt, index: 1, value: trimmed)
                bindText(updateStmt, index: 2, value: item.targetTitle)
                bindText(updateStmt, index: 3, value: item.targetAuthor)
                bindText(updateStmt, index: 4, value: item.targetUrl)
                bindText(updateStmt, index: 5, value: isoDate)
                bindText(updateStmt, index: 6, value: item.rawJson)
                bindText(updateStmt, index: 7, value: item.platform.rawValue)
                bindText(updateStmt, index: 8, value: item.externalId)
                if sqlite3_step(updateStmt) == SQLITE_DONE {
                    updated += 1
                }
            }
        }
        exec("COMMIT;")
        return (inserted, updated)
    }

    private func decodeCommentRow(_ stmt: OpaquePointer?, customKeywords: [String]) -> CommentItem? {
        guard let id = columnText(stmt, index: 0),
              let platRaw = columnText(stmt, index: 1),
              let platform = SocialPlatform(rawValue: platRaw),
              let externalId = columnText(stmt, index: 2),
              let text = columnText(stmt, index: 3),
              let sourceRaw = columnText(stmt, index: 8),
              let source = CommentSource(rawValue: sourceRaw),
              let statusRaw = columnText(stmt, index: 9),
              let status = CommentStatus(rawValue: statusRaw),
              let createdAtRaw = columnText(stmt, index: 12) else {
            return nil
        }

        let targetTitle = columnText(stmt, index: 4)
        let targetAuthor = columnText(stmt, index: 5)
        let targetUrl = columnText(stmt, index: 6)
        let commentedAt = AzDateFormatter.parseISO(columnText(stmt, index: 7))
        let errorMessage = columnText(stmt, index: 10)
        let isDemo = sqlite3_column_int(stmt, 11) == 1
        let createdAt = AzDateFormatter.parseISO(createdAtRaw) ?? Date()
        let deletedAt = AzDateFormatter.parseISO(columnText(stmt, index: 13))

        let reasons = RiskAnalyzer.computeReasons(
            text: text,
            commentedAt: commentedAt,
            customKeywords: customKeywords
        )

        return CommentItem(
            id: id,
            platform: platform,
            externalId: externalId,
            commentText: text,
            targetTitle: targetTitle,
            targetAuthor: targetAuthor,
            targetUrl: targetUrl,
            commentedAt: commentedAt,
            source: source,
            status: status,
            errorMessage: errorMessage,
            isDemo: isDemo,
            riskReasons: reasons,
            createdAt: createdAt,
            deletedAt: deletedAt
        )
    }

    func listComments(
        platform: SocialPlatform? = nil,
        status: CommentStatus? = nil,
        query: String = "",
        riskOnly: Bool = false,
        keywords: [String] = [],
        fromDate: Date? = nil,
        toDate: Date? = nil,
        sortOldestFirst: Bool = false
    ) -> [CommentItem] {
        var clauses: [String] = []
        var bindings: [String] = []

        if let platform {
            clauses.append("platform = ?")
            bindings.append(platform.rawValue)
        }
        if let status {
            clauses.append("status = ?")
            bindings.append(status.rawValue)
        }

        let whereClause = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")
        let direction = sortOldestFirst ? "ASC" : "DESC"
        let sql = """
        SELECT id, platform, external_id, comment_text, target_title, target_author,
               target_url, commented_at, source, status, error_message, is_demo,
               created_at, deleted_at
        FROM comments
        \(whereClause)
        ORDER BY COALESCE(commented_at, created_at) \(direction), created_at \(direction);
        """

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        for (idx, val) in bindings.enumerated() {
            bindText(stmt, index: Int32(idx + 1), value: val)
        }

        let azLocale = Locale(identifier: "az_AZ")
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(with: azLocale)
        let cleanedKeywords = keywords
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var results: [CommentItem] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let item = decodeCommentRow(stmt, customKeywords: cleanedKeywords) else { continue }

            if !needle.isEmpty {
                let haystack = [
                    item.commentText,
                    item.targetTitle ?? "",
                    item.targetAuthor ?? "",
                    item.externalId,
                ].joined(separator: " ").lowercased(with: azLocale)
                if !haystack.contains(needle) { continue }
            }

            if riskOnly && item.riskReasons.isEmpty {
                continue
            }

            if fromDate != nil || toDate != nil {
                guard let itemDate = item.commentedAt else { continue }
                if let fromDate, itemDate < fromDate { continue }
                if let toDate, itemDate > toDate { continue }
            }

            if !cleanedKeywords.isEmpty && !riskOnly {
                let lower = item.commentText.lowercased(with: azLocale)
                let hits = cleanedKeywords.contains { lower.contains($0.lowercased(with: azLocale)) }
                if !hits { continue }
            }

            results.append(item)
        }
        return results
    }

    func getQueuedComments() -> [CommentItem] {
        listComments(status: .queued, sortOldestFirst: true)
    }

    func getStats() -> DashboardStats {
        let all = listComments()
        var stats = DashboardStats()
        stats.backupCount = countBackups()

        for item in all {
            stats.total += 1
            if item.isDemo { stats.demoCount += 1 }
            if item.status != .deleted && !item.riskReasons.isEmpty {
                stats.riskCount += 1
            }
            switch item.platform {
            case .youtube: stats.youtubeTotal += 1
            case .instagram: stats.instagramTotal += 1
            }
            switch item.status {
            case .active: stats.active += 1
            case .queued: stats.queued += 1
            case .deleting: stats.deleting += 1
            case .deleted: stats.deleted += 1
            case .failed: stats.failed += 1
            }
        }
        return stats
    }

    private func countBackups() -> Int {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM backups;", -1, &stmt, nil) == SQLITE_OK else {
            return 0
        }
        defer { sqlite3_finalize(stmt) }
        return sqlite3_step(stmt) == SQLITE_ROW ? Int(sqlite3_column_int(stmt, 0)) : 0
    }

    @discardableResult
    func enqueueComments(_ ids: [String]) -> Int {
        guard !ids.isEmpty else { return 0 }
        let sql = "UPDATE comments SET status = 'queued', error_message = NULL WHERE id = ? AND status IN ('active', 'failed');"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(stmt) }

        var count = 0
        exec("BEGIN TRANSACTION;")
        for id in ids {
            sqlite3_reset(stmt)
            bindText(stmt, index: 1, value: id)
            if sqlite3_step(stmt) == SQLITE_DONE {
                count += Int(sqlite3_changes(db))
            }
        }
        exec("COMMIT;")
        return count
    }

    @discardableResult
    func clearQueue() -> Int {
        exec("UPDATE comments SET status = 'active' WHERE status = 'queued';")
        return Int(sqlite3_changes(db))
    }

    func requeueComment(id: String, reason: String?) {
        let sql = "UPDATE comments SET status = 'queued', error_message = ? WHERE id = ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: reason)
        bindText(stmt, index: 2, value: id)
        sqlite3_step(stmt)
    }

    @discardableResult
    func restoreComment(id: String) -> Bool {
        let sql = "UPDATE comments SET status = 'active', error_message = NULL WHERE id = ? AND status IN ('failed', 'queued');"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: id)
        sqlite3_step(stmt)
        return sqlite3_changes(db) > 0
    }

    func markCommentDeleting(id: String) {
        let sql = "UPDATE comments SET status = 'deleting', error_message = NULL WHERE id = ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: id)
        sqlite3_step(stmt)
    }

    @discardableResult
    func recordBackupAndMarkDeleted(id: String, mode: DeleteMode) -> BackupEntry? {
        let now = AzDateFormatter.isoString(Date())
        let selectSQL = "SELECT id, platform, external_id, comment_text, target_title, target_url, commented_at FROM comments WHERE id = ? LIMIT 1;"
        var selectStmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, selectSQL, -1, &selectStmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(selectStmt) }

        exec("BEGIN TRANSACTION;")
        bindText(selectStmt, index: 1, value: id)
        guard sqlite3_step(selectStmt) == SQLITE_ROW,
              let commentId = columnText(selectStmt, index: 0),
              let platRaw = columnText(selectStmt, index: 1),
              let platform = SocialPlatform(rawValue: platRaw),
              let commentText = columnText(selectStmt, index: 3) else {
            exec("ROLLBACK;")
            return nil
        }

        let externalId = columnText(selectStmt, index: 2)
        let targetTitle = columnText(selectStmt, index: 4)
        let targetUrl = columnText(selectStmt, index: 5)
        let commentedAtRaw = columnText(selectStmt, index: 6)

        let insertSQL = """
        INSERT INTO backups (
          comment_id, platform, external_id, comment_text, target_title,
          target_url, commented_at, delete_mode, backed_up_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
        """
        var insertStmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, insertSQL, -1, &insertStmt, nil) == SQLITE_OK else {
            exec("ROLLBACK;")
            return nil
        }
        defer { sqlite3_finalize(insertStmt) }

        bindText(insertStmt, index: 1, value: commentId)
        bindText(insertStmt, index: 2, value: platform.rawValue)
        bindText(insertStmt, index: 3, value: externalId)
        bindText(insertStmt, index: 4, value: commentText)
        bindText(insertStmt, index: 5, value: targetTitle)
        bindText(insertStmt, index: 6, value: targetUrl)
        bindText(insertStmt, index: 7, value: commentedAtRaw)
        bindText(insertStmt, index: 8, value: mode.rawValue)
        bindText(insertStmt, index: 9, value: now)

        guard sqlite3_step(insertStmt) == SQLITE_DONE else {
            exec("ROLLBACK;")
            return nil
        }
        let backupId = sqlite3_last_insert_rowid(db)

        let updateSQL = "UPDATE comments SET status = 'deleted', deleted_at = ?, error_message = NULL WHERE id = ?;"
        var updateStmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, updateSQL, -1, &updateStmt, nil) == SQLITE_OK else {
            exec("ROLLBACK;")
            return nil
        }
        defer { sqlite3_finalize(updateStmt) }
        bindText(updateStmt, index: 1, value: now)
        bindText(updateStmt, index: 2, value: id)
        sqlite3_step(updateStmt)

        exec("COMMIT;")

        return BackupEntry(
            id: backupId,
            commentId: commentId,
            platform: platform,
            externalId: externalId,
            commentText: commentText,
            targetTitle: targetTitle,
            targetUrl: targetUrl,
            commentedAt: AzDateFormatter.parseISO(commentedAtRaw),
            deleteMode: mode,
            backedUpAt: AzDateFormatter.parseISO(now) ?? Date()
        )
    }

    func markCommentFailed(id: String, error: String) {
        let sql = "UPDATE comments SET status = 'failed', error_message = ? WHERE id = ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: error)
        bindText(stmt, index: 2, value: id)
        sqlite3_step(stmt)
    }

    func listAccounts() -> [AccountState] {
        let sql = "SELECT platform, status, username, has_api_token, last_synced_at, updated_at FROM accounts ORDER BY platform DESC;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        var list: [AccountState] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let platRaw = columnText(stmt, index: 0),
                  let platform = SocialPlatform(rawValue: platRaw),
                  let statusRaw = columnText(stmt, index: 1),
                  let status = AccountConnectionStatus(rawValue: statusRaw) else {
                continue
            }
            list.append(
                AccountState(
                    platform: platform,
                    status: status,
                    username: columnText(stmt, index: 2),
                    hasApiToken: sqlite3_column_int(stmt, 3) == 1,
                    lastSyncedAt: AzDateFormatter.parseISO(columnText(stmt, index: 4)),
                    updatedAt: AzDateFormatter.parseISO(columnText(stmt, index: 5)) ?? Date()
                )
            )
        }
        return list
    }

    func setAccountStatus(platform: SocialPlatform, status: AccountConnectionStatus, username: String? = nil) {
        let now = AzDateFormatter.isoString(Date())
        let sql = username != nil
            ? "UPDATE accounts SET status = ?, username = ?, updated_at = ? WHERE platform = ?;"
            : "UPDATE accounts SET status = ?, updated_at = ? WHERE platform = ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: status.rawValue)
        if let username {
            bindText(stmt, index: 2, value: username)
            bindText(stmt, index: 3, value: now)
            bindText(stmt, index: 4, value: platform.rawValue)
        } else {
            bindText(stmt, index: 2, value: now)
            bindText(stmt, index: 3, value: platform.rawValue)
        }
        sqlite3_step(stmt)
    }

    func setAccountLastSynced(platform: SocialPlatform) {
        let now = AzDateFormatter.isoString(Date())
        let sql = "UPDATE accounts SET last_synced_at = ?, status = 'connected', updated_at = ? WHERE platform = ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: now)
        bindText(stmt, index: 2, value: now)
        bindText(stmt, index: 3, value: platform.rawValue)
        sqlite3_step(stmt)
    }

    func setAccountHasToken(platform: SocialPlatform, hasToken: Bool) {
        let now = AzDateFormatter.isoString(Date())
        let sql = "UPDATE accounts SET has_api_token = ?, updated_at = ? WHERE platform = ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, hasToken ? 1 : 0)
        bindText(stmt, index: 2, value: now)
        bindText(stmt, index: 3, value: platform.rawValue)
        sqlite3_step(stmt)
    }

    func listBackups() -> [BackupEntry] {
        let sql = """
        SELECT id, comment_id, platform, external_id, comment_text, target_title,
               target_url, commented_at, delete_mode, backed_up_at
        FROM backups
        ORDER BY id DESC;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        var list: [BackupEntry] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let commentId = columnText(stmt, index: 1),
                  let platRaw = columnText(stmt, index: 2),
                  let platform = SocialPlatform(rawValue: platRaw),
                  let text = columnText(stmt, index: 4),
                  let modeRaw = columnText(stmt, index: 8),
                  let mode = DeleteMode(rawValue: modeRaw),
                  let backedUpRaw = columnText(stmt, index: 9) else {
                continue
            }
            list.append(
                BackupEntry(
                    id: sqlite3_column_int64(stmt, 0),
                    commentId: commentId,
                    platform: platform,
                    externalId: columnText(stmt, index: 3),
                    commentText: text,
                    targetTitle: columnText(stmt, index: 5),
                    targetUrl: columnText(stmt, index: 6),
                    commentedAt: AzDateFormatter.parseISO(columnText(stmt, index: 7)),
                    deleteMode: mode,
                    backedUpAt: AzDateFormatter.parseISO(backedUpRaw) ?? Date()
                )
            )
        }
        return list
    }

    func exportBackupsCSV() -> String {
        func escape(_ raw: String?) -> String {
            let safe = (raw ?? "").replacingOccurrences(of: "\"", with: "\"\"")
            return "\"\(safe)\""
        }

        var lines = ["id,platform,external_id,comment_text,target_title,target_url,commented_at,delete_mode,backed_up_at"]
        for b in listBackups() {
            lines.append([
                escape(String(b.id)),
                escape(b.platform.rawValue),
                escape(b.externalId),
                escape(b.commentText),
                escape(b.targetTitle),
                escape(b.targetUrl),
                escape(b.commentedAt.map { AzDateFormatter.isoString($0) }),
                escape(b.deleteMode.rawValue),
                escape(AzDateFormatter.isoString(b.backedUpAt)),
            ].joined(separator: ","))
        }
        return "\u{FEFF}" + lines.joined(separator: "\n")
    }

    func exportBackupsJSON() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return (try? encoder.encode(listBackups())) ?? Data("[]".utf8)
    }

    @discardableResult
    func seedDemoComments() -> (inserted: Int, updated: Int) {
        let samples: [CommentUpsertInput] = [
            .init(platform: .youtube, externalId: "demo_yt_001", commentText: "Bu izah çox aydın oldu, TypeScript generic hissəsini nəhayət tam başa düşdüm.", targetTitle: "TypeScript Dərinliklərinə Giriş — 40 Dəqiqə", targetAuthor: "DevBaku", targetUrl: "https://www.youtube.com/watch?v=demo1&lc=demo_yt_001", commentedAt: AzDateFormatter.parseISO("2026-09-14T18:20:00Z"), source: .demo, isDemo: true),
            .init(platform: .youtube, externalId: "demo_yt_002", commentText: "Bu nə biabır səs keyfiyyətidir?! İki dəqiqədən artıq baxmaq mümkün deyil.", targetTitle: "Canlı Texnologiya Podkastı #19", targetAuthor: "TechCastAZ", targetUrl: "https://www.youtube.com/watch?v=demo2&lc=demo_yt_002", commentedAt: AzDateFormatter.parseISO("2021-04-11T10:15:00Z"), source: .demo, isDemo: true),
            .init(platform: .youtube, externalId: "demo_yt_003", commentText: "Pul qazanmaq üçün bu linkə keçin: https://example.com/crypto-bonus", targetTitle: "Kripto Bazarında Son Xəbərlər", targetAuthor: "CryptoDaily", targetUrl: "https://www.youtube.com/watch?v=demo3&lc=demo_yt_003", commentedAt: AzDateFormatter.parseISO("2022-01-23T22:05:00Z"), source: .demo, isDemo: true),
            .init(platform: .youtube, externalId: "demo_yt_004", commentText: "Köhnə kameradan bu obyektivə keçmək məncə daha sərfəlidir, test videosuna görə sağ ol.", targetTitle: "Sony A6700 vs Fuji X-S20 Müqayisə", targetAuthor: "LensLab", targetUrl: "https://www.youtube.com/watch?v=demo4&lc=demo_yt_004", commentedAt: AzDateFormatter.parseISO("2025-11-02T14:40:00Z"), source: .demo, isDemo: true),
            .init(platform: .youtube, externalId: "demo_yt_005", commentText: "TAMAMILƏ AXMAQ QƏRARDIR BU YENİLƏMƏ, HƏR ŞEYİ XARAB ETDİLƏR!!!", targetTitle: "Yeni Əməliyyat Sistemi İcmalı", targetAuthor: "OSReview", targetUrl: "https://www.youtube.com/watch?v=demo5&lc=demo_yt_005", commentedAt: AzDateFormatter.parseISO("2020-08-19T19:50:00Z"), source: .demo, isDemo: true),
            .init(platform: .youtube, externalId: "demo_yt_006", commentText: "Great breakdown of local-first SQLite architecture. Zero cold starts is huge.", targetTitle: "Why Local-First Apps Are Winning", targetAuthor: "SoftwareDesign", targetUrl: "https://www.youtube.com/watch?v=demo6&lc=demo_yt_006", commentedAt: AzDateFormatter.parseISO("2026-03-08T09:12:00Z"), source: .demo, isDemo: true),
            .init(platform: .youtube, externalId: "demo_yt_007", commentText: "2019-cu ildə bunu almışdım, hələ də işləyir amma batareyası tez bitir.", targetTitle: "MacBook Pro Uzunmüddətli İstifadə", targetAuthor: "GearNotes", targetUrl: "https://www.youtube.com/watch?v=demo7&lc=demo_yt_007", commentedAt: AzDateFormatter.parseISO("2019-12-04T16:33:00Z"), source: .demo, isDemo: true),
            .init(platform: .instagram, externalId: "demo_ig_001", commentText: "Çox gözəl kadrdır, işıq seçimi tam yerində alınıb.", targetTitle: "@bakustreets postu", targetAuthor: "bakustreets", targetUrl: "https://www.instagram.com/p/demo_ig_001/", commentedAt: AzDateFormatter.parseISO("2026-10-18T11:45:00Z"), source: .demo, isDemo: true),
            .init(platform: .instagram, externalId: "demo_ig_002", commentText: "Bu qiymətə satan səhifəyə inanmayın, tam scam kimi görünür?!", targetTitle: "@gadgetdeals.az postu", targetAuthor: "gadgetdeals.az", targetUrl: "https://www.instagram.com/p/demo_ig_002/", commentedAt: AzDateFormatter.parseISO("2022-06-30T15:10:00Z"), source: .demo, isDemo: true),
            .init(platform: .instagram, externalId: "demo_ig_003", commentText: "Məkanın ünvanını DM-ə ata bilərsiniz? Həftəsonu getməyi düşünürəm.", targetTitle: "@coffee.baku postu", targetAuthor: "coffee.baku", targetUrl: "https://www.instagram.com/p/demo_ig_003/", commentedAt: AzDateFormatter.parseISO("2026-06-12T13:25:00Z"), source: .demo, isDemo: true),
            .init(platform: .instagram, externalId: "demo_ig_004", commentText: "Köhnə yarışmadan xatirə qaldı, o vaxt çox həyəcanlı idik.", targetTitle: "@hackathon.az postu", targetAuthor: "hackathon.az", targetUrl: "https://www.instagram.com/p/demo_ig_004/", commentedAt: AzDateFormatter.parseISO("2020-02-15T20:00:00Z"), source: .demo, isDemo: true),
            .init(platform: .instagram, externalId: "demo_ig_005", commentText: "BU SƏHİFƏNİ İZLƏMƏYƏ DƏYMƏZ, RƏZİL XİDMƏT GÖSTƏRDİLƏR!!!", targetTitle: "@fastdelivery.example postu", targetAuthor: "fastdelivery.example", targetUrl: "https://www.instagram.com/p/demo_ig_005/", commentedAt: AzDateFormatter.parseISO("2021-10-03T17:42:00Z"), source: .demo, isDemo: true),
            .init(platform: .instagram, externalId: "demo_ig_006", commentText: "Reels-də istifadə etdiyin musiqinin adını yaza bilərsən?", targetTitle: "@design.minimal reels", targetAuthor: "design.minimal", targetUrl: "https://www.instagram.com/reel/demo_ig_006/", commentedAt: AzDateFormatter.parseISO("2025-07-21T08:55:00Z"), source: .demo, isDemo: true),
            .init(platform: .instagram, externalId: "demo_ig_007", commentText: "Link in bio yoxlayın: https://example.com/old-promo-2021", targetTitle: "@oldpromo.archive postu", targetAuthor: "oldpromo.archive", targetUrl: "https://www.instagram.com/p/demo_ig_007/", commentedAt: AzDateFormatter.parseISO("2021-03-09T12:00:00Z"), source: .demo, isDemo: true),
        ]
        return upsertComments(samples)
    }

    @discardableResult
    func clearDemoComments() -> Int {
        exec("DELETE FROM comments WHERE is_demo = 1;")
        return Int(sqlite3_changes(db))
    }

    @discardableResult
    func purgeStaleInstagramTimestampRows() -> Int {
        let rows = listComments(platform: .instagram)
        let regex = try? NSRegularExpression(pattern: #"^\d+\s*[smhdwy]$"#, options: [.caseInsensitive])
        let staleIds = rows.compactMap { item -> String? in
            guard item.source == .liveSync else { return nil }
            let trimmed = item.commentText.trimmingCharacters(in: .whitespacesAndNewlines)
            let ns = trimmed as NSString
            let isOnlyAge = regex?.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)) != nil
            return isOnlyAge ? item.id : nil
        }
        guard !staleIds.isEmpty else { return 0 }
        let sql = "DELETE FROM comments WHERE id = ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(stmt) }
        var removed = 0
        exec("BEGIN TRANSACTION;")
        for id in staleIds {
            sqlite3_reset(stmt)
            bindText(stmt, index: 1, value: id)
            if sqlite3_step(stmt) == SQLITE_DONE {
                removed += Int(sqlite3_changes(db))
            }
        }
        exec("COMMIT;")
        return removed
    }
}
