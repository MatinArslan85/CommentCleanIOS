import Foundation

enum RiskAnalyzer {
    private static let builtInTerms = [
        "axmaq",
        "biabır",
        "biabir",
        "rəzil",
        "rezil",
        "səfeh",
        "sefeh",
        "idiot",
        "stupid",
        "moron",
        "trash",
        "scam",
        "spam",
        "fake",
        "free crypto",
        "pul qazan",
        "link in bio",
    ]

    private static let urlRegex = try? NSRegularExpression(
        pattern: #"https?://|www\.|t\.me/"#,
        options: [.caseInsensitive]
    )

    private static let punctuationRegex = try? NSRegularExpression(
        pattern: #"\?!|!\?|!{3,}"#,
        options: []
    )

    private static let azLocale = Locale(identifier: "az_AZ")

    static func computeReasons(
        text: String,
        commentedAt: Date?,
        customKeywords: [String] = []
    ) -> [String] {
        var reasons: [String] = []
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        let lower = text.lowercased(with: azLocale)

        if let urlRegex, urlRegex.firstMatch(in: text, range: fullRange) != nil {
            reasons.append("Keçid (link) ehtiva edir")
        }

        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        if letters.count >= 12 {
            var upperCount = 0
            for scalar in letters {
                let s = String(scalar)
                let up = s.uppercased(with: azLocale)
                let low = s.lowercased(with: azLocale)
                if s == up && s != low {
                    upperCount += 1
                }
            }
            if Double(upperCount) / Double(letters.count) >= 0.72 {
                reasons.append("Böyük hərflərlə yazılıb")
            }
        }

        if let punctuationRegex, punctuationRegex.firstMatch(in: text, range: fullRange) != nil {
            reasons.append("Emosional / kəskin intonasiya")
        }

        let nsLower = lower as NSString
        let lowerRange = NSRange(location: 0, length: nsLower.length)
        for term in builtInTerms {
            let escaped = NSRegularExpression.escapedPattern(for: term)
            let pattern = #"(?<![\p{L}\p{N}])"# + escaped
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
               regex.firstMatch(in: lower, range: lowerRange) != nil {
                reasons.append("Həssas ifadə: \"\(term)\"")
                break
            }
        }

        for rawKeyword in customKeywords {
            let trimmed = rawKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if lower.contains(trimmed.lowercased(with: azLocale)) {
                reasons.append("Açar söz: \"\(trimmed)\"")
            }
        }

        if let commentedAt {
            let threeYearsSeconds: TimeInterval = 3 * 365 * 24 * 60 * 60
            if Date().timeIntervalSince(commentedAt) >= threeYearsSeconds {
                reasons.append("3 ildən köhnə şərh")
            }
        }

        return reasons
    }
}
