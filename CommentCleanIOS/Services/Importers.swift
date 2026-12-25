import CryptoKit
import Foundation

enum MetaUTF8Decoder {
    private static let mojibakeRegex = try? NSRegularExpression(
        pattern: #"[\u00c2-\u00f4][\u0080-\u00bf]"#,
        options: []
    )

    static func decodeMojibake(_ str: String) -> String {
        guard !str.isEmpty else { return str }
        // Only attempt decoding when every scalar fits inside Latin-1 (0x00...0xFF)
        guard str.unicodeScalars.allSatisfy({ $0.value <= 0xFF }) else { return str }
        guard let mojibakeRegex else { return str }

        let ns = str as NSString
        let rawMatches = mojibakeRegex.numberOfMatches(in: str, range: NSRange(location: 0, length: ns.length))
        guard rawMatches > 0 else { return str }

        guard let latin1Data = str.data(using: .isoLatin1),
              let decoded = String(data: latin1Data, encoding: .utf8),
              !decoded.contains("\u{FFFD}") else {
            return str
        }

        let decodedNS = decoded as NSString
        let decodedMatches = mojibakeRegex.numberOfMatches(in: decoded, range: NSRange(location: 0, length: decodedNS.length))
        return decodedMatches < rawMatches ? decoded : str
    }
}

enum ImporterError: LocalizedError {
    case invalidEncoding
    case invalidJSON
    case missingCommentTextColumn

    var errorDescription: String? {
        switch self {
        case .invalidEncoding: "Fayl UTF-8 formatında oxuna bilmədi."
        case .invalidJSON: "JSON faylının strukturu tanınmadı."
        case .missingCommentTextColumn: "CSV faylında \"Comment Text\" sütunu tapılmadı."
        }
    }
}

private func sha1Prefix(_ input: String, length: Int = 16) -> String {
    let digest = Insecure.SHA1.hash(data: Data(input.utf8))
    let hex = digest.map { String(format: "%02x", $0) }.joined()
    return String(hex.prefix(length))
}

enum InstagramExportParser {
    static func parse(jsonString: String) throws -> (items: [CommentUpsertInput], skipped: Int) {
        guard let data = jsonString.data(using: .utf8) else {
            throw ImporterError.invalidEncoding
        }
        let parsed = try JSONSerialization.jsonObject(with: data)
        let entries = extractEntries(from: parsed)
        var items: [CommentUpsertInput] = []
        var skipped = 0

        for entry in entries {
            guard let stringMap = entry["string_map_data"] as? [String: Any] else {
                skipped += 1
                continue
            }

            let commentDict = (stringMap["Comment"] ?? stringMap["comment"] ?? stringMap["Value"]) as? [String: Any]
            let rawText = (commentDict?["value"] as? String) ?? ""
            let text = MetaUTF8Decoder.decodeMojibake(rawText).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                skipped += 1
                continue
            }

            let ownerDict = (stringMap["Media Owner"] ?? stringMap["Owner"] ?? stringMap["Author"]) as? [String: Any]
            let rawOwner = (ownerDict?["value"] as? String) ?? ""
            let cleanedOwner = MetaUTF8Decoder.decodeMojibake(rawOwner)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "^@", with: "", options: .regularExpression)
            let owner = cleanedOwner.isEmpty ? nil : cleanedOwner

            let timeDict = (stringMap["Time"] ?? stringMap["time"] ?? stringMap["Timestamp"]) as? [String: Any]
            let rawTs = (timeDict?["timestamp"] as? NSNumber)?.doubleValue
            let commentedAt: Date? = rawTs.flatMap { ts in
                guard ts > 0 else { return nil }
                return Date(timeIntervalSince1970: ts > 1_000_000_000_000 ? ts / 1000.0 : ts)
            }

            let mediaList = entry["media_list_data"] as? [[String: Any]]
            let href = (mediaList?.first?["uri"] as? String)
                ?? (commentDict?["href"] as? String)
                ?? (ownerDict?["href"] as? String)
                ?? owner.map { "https://www.instagram.com/\($0)/" }

            let titleRaw = (entry["title"] as? String).map { MetaUTF8Decoder.decodeMojibake($0) }
            let targetTitle = owner.map { "@\($0) postu" } ?? titleRaw ?? "Instagram şərhi"
            let externalId = "ig_" + sha1Prefix("\(rawTs ?? 0)|\(owner ?? "")|\(text)")
            let rawJsonData = try? JSONSerialization.data(withJSONObject: entry)
            let rawJson = rawJsonData.flatMap { String(data: $0, encoding: .utf8) }

            items.append(
                CommentUpsertInput(
                    platform: .instagram,
                    externalId: externalId,
                    commentText: text,
                    targetTitle: targetTitle,
                    targetAuthor: owner,
                    targetUrl: href,
                    commentedAt: commentedAt,
                    source: .archiveImport,
                    rawJson: rawJson
                )
            )
        }
        return (items, skipped)
    }

    private static func extractEntries(from parsed: Any) -> [[String: Any]] {
        if let arr = parsed as? [[String: Any]] {
            return arr
        }
        if let dict = parsed as? [String: Any] {
            var collected: [[String: Any]] = []
            for key in ["comments_media_comments", "comments_reels_comments"] {
                if let arr = dict[key] as? [[String: Any]] {
                    collected.append(contentsOf: arr)
                }
            }
            if !collected.isEmpty { return collected }
            for val in dict.values {
                if let arr = val as? [[String: Any]], arr.contains(where: { $0["string_map_data"] != nil }) {
                    collected.append(contentsOf: arr)
                }
            }
            return collected
        }
        return []
    }
}

enum YouTubeTakeoutParser {
    static func parseCSVRows(_ input: String) -> [[String]] {
        let cleaned = input.hasPrefix("\u{FEFF}") ? String(input.dropFirst()) : input
        let chars = Array(cleaned)
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var i = 0

        while i < chars.count {
            let ch = chars[i]
            if inQuotes {
                if ch == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" {
                        field.append("\"")
                        i += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(ch)
                }
                i += 1
                continue
            }

            if ch == "\"" {
                inQuotes = true
            } else if ch == "," {
                row.append(field)
                field = ""
            } else if ch == "\r" {
                if i + 1 < chars.count && chars[i + 1] == "\n" {
                    i += 1
                }
                row.append(field)
                rows.append(row)
                row = []
                field = ""
            } else if ch == "\n" {
                row.append(field)
                rows.append(row)
                row = []
                field = ""
            } else {
                field.append(ch)
            }
            i += 1
        }

        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }

        return rows.filter { $0.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
    }

    static func extractRichText(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if (trimmed.hasPrefix("{") || trimmed.hasPrefix("[")),
           let data = trimmed.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) {
            if let dict = obj as? [String: Any] {
                if let runs = dict["runs"] as? [[String: Any]] {
                    let joined = runs.compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
                    if !joined.isEmpty { return joined }
                }
                if let text = dict["text"] as? String, !text.isEmpty {
                    return text.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            } else if let arr = obj as? [[String: Any]] {
                let joined = arr.compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
                if !joined.isEmpty { return joined }
            }
        }
        return trimmed
    }

    static func parse(filename: String, content: String) throws -> (items: [CommentUpsertInput], skipped: Int) {
        let lowerName = filename.lowercased()
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)

        if lowerName.hasSuffix(".json") || (!lowerName.hasSuffix(".csv") && (trimmed.hasPrefix("[") || trimmed.hasPrefix("{"))) {
            guard let data = trimmed.data(using: .utf8) else { throw ImporterError.invalidEncoding }
            let obj = try JSONSerialization.jsonObject(with: data)
            let list: [[String: Any]]
            if let arr = obj as? [[String: Any]] {
                list = arr
            } else if let dict = obj as? [String: Any], let arr = dict["items"] as? [[String: Any]] {
                list = arr
            } else {
                list = []
            }

            var items: [CommentUpsertInput] = []
            var skipped = 0
            for entry in list {
                let rawText = (entry["commentText"] as? String)
                    ?? (entry["comment_text"] as? String)
                    ?? (entry["text"] as? String)
                    ?? ""
                let text = extractRichText(rawText)
                guard !text.isEmpty else {
                    skipped += 1
                    continue
                }
                let videoId = (entry["videoId"] as? String) ?? (entry["video_id"] as? String)
                let commentId = (entry["commentId"] as? String) ?? (entry["comment_id"] as? String) ?? (entry["id"] as? String)
                let tsRaw = (entry["commentedAt"] as? String) ?? (entry["timestamp"] as? String) ?? (entry["publishedAt"] as? String)
                let externalId = commentId ?? ("yt_hash_" + sha1Prefix("\(videoId ?? "")|\(tsRaw ?? "")|\(text)"))
                let url = (entry["targetUrl"] as? String) ?? videoId.map {
                    "https://www.youtube.com/watch?v=\($0)\(commentId.map { "&lc=\($0)" } ?? "")"
                }
                items.append(
                    CommentUpsertInput(
                        platform: .youtube,
                        externalId: externalId,
                        commentText: text,
                        targetTitle: (entry["targetTitle"] as? String) ?? videoId.map { "YouTube Video (\($0))" } ?? "YouTube şərhi",
                        targetAuthor: entry["channelId"] as? String,
                        targetUrl: url,
                        commentedAt: AzDateFormatter.parseISO(tsRaw),
                        source: .archiveImport
                    )
                )
            }
            return (items, skipped)
        }

        let rows = parseCSVRows(content)
        guard rows.count >= 2 else { return ([], rows.count) }
        let headers = rows[0].map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

        func findCol(_ candidates: [String]) -> Int? {
            for c in candidates {
                if let idx = headers.firstIndex(of: c.lowercased()) { return idx }
            }
            return nil
        }

        guard let textIdx = findCol(["Comment Text", "comment_text", "text", "comment"]) else {
            throw ImporterError.missingCommentTextColumn
        }
        let commentIdIdx = findCol(["Comment ID", "comment_id", "id"])
        let videoIdIdx = findCol(["Video ID", "video_id"])
        let tsIdx = findCol(["Comment Create Timestamp", "timestamp", "created_at", "published_at"])
        let channelIdx = findCol(["Channel ID", "channel_id"])

        var items: [CommentUpsertInput] = []
        var skipped = 0

        for row in rows.dropFirst() {
            let rawText = textIdx < row.count ? row[textIdx] : ""
            let text = extractRichText(rawText)
            guard !text.isEmpty else {
                skipped += 1
                continue
            }
            let commentId = commentIdIdx.flatMap { $0 < row.count ? row[$0].trimmingCharacters(in: .whitespacesAndNewlines) : nil } ?? ""
            let videoId = videoIdIdx.flatMap { $0 < row.count ? row[$0].trimmingCharacters(in: .whitespacesAndNewlines) : nil } ?? ""
            let tsRaw = tsIdx.flatMap { $0 < row.count ? row[$0].trimmingCharacters(in: .whitespacesAndNewlines) : nil } ?? ""
            let channelId = channelIdx.flatMap { $0 < row.count ? row[$0].trimmingCharacters(in: .whitespacesAndNewlines) : nil }

            let externalId = !commentId.isEmpty
                ? commentId
                : "yt_hash_" + sha1Prefix("\(videoId)|\(tsRaw)|\(text)")

            let targetUrl: String? = videoId.isEmpty ? nil : {
                let encodedVideo = videoId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? videoId
                let lcPart = commentId.isEmpty ? "" : "&lc=" + (commentId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? commentId)
                return "https://www.youtube.com/watch?v=\(encodedVideo)\(lcPart)"
            }()

            items.append(
                CommentUpsertInput(
                    platform: .youtube,
                    externalId: externalId,
                    commentText: text,
                    targetTitle: videoId.isEmpty ? "YouTube şərhi" : "YouTube Video (\(videoId))",
                    targetAuthor: (channelId?.isEmpty == true) ? nil : channelId,
                    targetUrl: targetUrl,
                    commentedAt: AzDateFormatter.parseISO(tsRaw),
                    source: .archiveImport
                )
            )
        }
        return (items, skipped)
    }
}
