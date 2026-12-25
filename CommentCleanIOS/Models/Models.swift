import Foundation

enum SocialPlatform: String, CaseIterable, Codable, Identifiable {
    case youtube
    case instagram

    var id: String { rawValue }

    var title: String {
        switch self {
        case .youtube: "YouTube"
        case .instagram: "Instagram"
        }
    }

    var subtitle: String {
        switch self {
        case .youtube: "Google My Activity"
        case .instagram: "Your Activity → Comments"
        }
    }

    var activityURL: URL {
        switch self {
        case .youtube:
            URL(string: "https://myactivity.google.com/page?utm_source=my-activity&hl=en&page=youtube_comments")!
        case .instagram:
            URL(string: "https://www.instagram.com/your_activity/interactions/comments/")!
        }
    }

    var loginURL: URL {
        switch self {
        case .youtube:
            activityURL
        case .instagram:
            URL(string: "https://www.instagram.com/accounts/login/")!
        }
    }
}

enum CommentStatus: String, CaseIterable, Codable, Identifiable {
    case active
    case queued
    case deleting
    case deleted
    case failed

    var id: String { rawValue }

    var label: String {
        switch self {
        case .active: "Aktiv"
        case .queued: "Növbədə"
        case .deleting: "Silinir..."
        case .deleted: "Silindi"
        case .failed: "Xəta"
        }
    }
}

enum CommentSource: String, Codable {
    case liveSync = "live_sync"
    case archiveImport = "archive_import"
    case demo
}

enum DeleteMode: String, Codable {
    case dryRun = "dry_run"
    case live

    var label: String {
        switch self {
        case .dryRun: "Simulyasiya"
        case .live: "Canlı"
        }
    }
}

enum AccountConnectionStatus: String, Codable {
    case disconnected
    case loginOpen = "login_open"
    case connected
    case syncing

    var label: String {
        switch self {
        case .disconnected: "Qoşulmayıb"
        case .loginOpen: "Giriş gözlənilir"
        case .connected: "Qoşulub"
        case .syncing: "Sinxron gedir..."
        }
    }
}

struct CommentItem: Identifiable, Equatable {
    let id: String
    let platform: SocialPlatform
    let externalId: String
    let commentText: String
    let targetTitle: String?
    let targetAuthor: String?
    let targetUrl: String?
    let commentedAt: Date?
    let source: CommentSource
    let status: CommentStatus
    let errorMessage: String?
    let isDemo: Bool
    let riskReasons: [String]
    let createdAt: Date
    let deletedAt: Date?

    var canSelectForDeletion: Bool {
        status == .active || status == .failed
    }
}

struct CommentUpsertInput {
    let platform: SocialPlatform
    let externalId: String
    let commentText: String
    let targetTitle: String?
    let targetAuthor: String?
    let targetUrl: String?
    let commentedAt: Date?
    let source: CommentSource
    let isDemo: Bool
    let rawJson: String?

    init(
        platform: SocialPlatform,
        externalId: String,
        commentText: String,
        targetTitle: String? = nil,
        targetAuthor: String? = nil,
        targetUrl: String? = nil,
        commentedAt: Date? = nil,
        source: CommentSource,
        isDemo: Bool = false,
        rawJson: String? = nil
    ) {
        self.platform = platform
        self.externalId = externalId
        self.commentText = commentText
        self.targetTitle = targetTitle
        self.targetAuthor = targetAuthor
        self.targetUrl = targetUrl
        self.commentedAt = commentedAt
        self.source = source
        self.isDemo = isDemo
        self.rawJson = rawJson
    }
}

struct AccountState: Identifiable, Equatable {
    let platform: SocialPlatform
    let status: AccountConnectionStatus
    let username: String?
    let hasApiToken: Bool
    let lastSyncedAt: Date?
    let updatedAt: Date

    var id: String { platform.rawValue }
}

struct BackupEntry: Identifiable, Equatable, Codable {
    let id: Int64
    let commentId: String
    let platform: SocialPlatform
    let externalId: String?
    let commentText: String
    let targetTitle: String?
    let targetUrl: String?
    let commentedAt: Date?
    let deleteMode: DeleteMode
    let backedUpAt: Date
}

struct QueueSettings: Equatable {
    var dryRun: Bool = true
    var minDelayMs: Int = 3000
    var maxDelayMs: Int = 6500
    var batchPauseEvery: Int = 25
}

enum QueueRunState: Equatable {
    case idle
    case running
    case paused
}

struct QueueLogItem: Identifiable, Equatable {
    enum Level: String {
        case info
        case success
        case warn
        case error
    }

    let id = UUID()
    let time: Date
    let level: Level
    let message: String
}

struct DashboardStats: Equatable {
    var total = 0
    var active = 0
    var queued = 0
    var deleting = 0
    var deleted = 0
    var failed = 0
    var riskCount = 0
    var backupCount = 0
    var demoCount = 0
    var youtubeTotal = 0
    var instagramTotal = 0
}

enum DateRangePreset: String, CaseIterable, Identifiable {
    case all
    case last7Days
    case last30Days
    case last6Months
    case last1Year
    case olderThan1Year
    case custom

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: "Bütün tarixlər"
        case .last7Days: "Son 7 gün"
        case .last30Days: "Son 30 gün"
        case .last6Months: "Son 6 ay"
        case .last1Year: "Son 1 il"
        case .olderThan1Year: "1 ildən köhnə"
        case .custom: "Xüsusi aralıq"
        }
    }
}

enum AzDateFormatter {
    private static let months = [
        "yan", "fev", "mar", "apr", "may", "iyn",
        "iyl", "avq", "sen", "okt", "noy", "dek",
    ]

    private static let calendar = Calendar(identifier: .gregorian)

    static func formatDate(_ date: Date?) -> String {
        guard let date else { return "Tarix yoxdur" }
        let comps = calendar.dateComponents([.day, .month, .year], from: date)
        guard let day = comps.day, let month = comps.month, let year = comps.year,
              month >= 1 && month <= 12 else {
            return "Tarix yoxdur"
        }
        return "\(day) \(months[month - 1]) \(year)"
    }

    static func formatTime(_ date: Date) -> String {
        let comps = calendar.dateComponents([.hour, .minute, .second], from: date)
        return String(format: "%02d:%02d:%02d", comps.hour ?? 0, comps.minute ?? 0, comps.second ?? 0)
    }

    static func isoString(_ date: Date) -> String {
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fmt.string(from: date)
    }

    static func parseISO(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let lower = trimmed.lowercased()
        let cal = calendar
        if lower == "today" || lower.hasPrefix("today") {
            return Date()
        }
        if lower == "yesterday" || lower.hasPrefix("yesterday") {
            return cal.date(byAdding: .day, value: -1, to: Date())
        }

        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = fractional.date(from: trimmed) { return d }

        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        if let d = standard.date(from: trimmed) { return d }

        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        for format in ["yyyy-MM-dd HH:mm:ss 'UTC'", "yyyy-MM-dd HH:mm:ss", "MMM d, yyyy", "MMMM d, yyyy", "yyyy-MM-dd"] {
            df.dateFormat = format
            if let d = df.date(from: trimmed) { return d }
        }

        // Google My Activity current-year dates like "Dec 24" or "Oct 18"
        let currentYear = cal.component(.year, from: Date())
        for format in ["MMM d yyyy", "MMMM d yyyy"] {
            df.dateFormat = format
            if let d = df.date(from: "\(trimmed) \(currentYear)") {
                return d > Date() ? cal.date(byAdding: .year, value: -1, to: d) : d
            }
        }
        return nil
    }
}
