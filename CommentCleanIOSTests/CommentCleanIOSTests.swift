import XCTest
@testable import CommentCleanIOS

final class CommentCleanIOSTests: XCTestCase {
    private func toMetaLatin1(_ utf8: String) -> String {
        String(data: Data(utf8.utf8), encoding: .isoLatin1)!
    }

    func testMetaMojibakeDecodingFixesAzerbaijani() {
        let original = "Çox gözəl şərh, təşəkkür edirəm!"
        let mojibake = toMetaLatin1(original)
        XCTAssertNotEqual(mojibake, original)
        XCTAssertEqual(MetaUTF8Decoder.decodeMojibake(mojibake), original)
        XCTAssertEqual(MetaUTF8Decoder.decodeMojibake(original), original)
    }

    func testRiskAnalyzerUsesWordBoundaries() {
        let safe = RiskAnalyzer.computeReasons(
            text: "Bu videoya baxmaq çox maraqlıdır.",
            commentedAt: Date()
        )
        XCTAssertTrue(safe.isEmpty, "baxmaq must not false-match axmaq")

        let flagged = RiskAnalyzer.computeReasons(
            text: "Tamamilə axmaq qərardır",
            commentedAt: Date()
        )
        XCTAssertTrue(flagged.contains { $0.contains("axmaq") })
    }

    func testInstagramExportParserHandlesArrayAndWrappedObject() throws {
        let azText = "Bu çox gözəl fotodur"
        let arrayJSON = """
        [
          {
            "string_map_data": {
              "Comment": { "value": "\(toMetaLatin1(azText))" },
              "Media Owner": { "value": "baku.studio" },
              "Time": { "timestamp": 1700000000 }
            }
          }
        ]
        """
        let arrParsed = try InstagramExportParser.parse(jsonString: arrayJSON)
        XCTAssertEqual(arrParsed.items.count, 1)
        XCTAssertEqual(arrParsed.items[0].commentText, azText)
        XCTAssertEqual(arrParsed.items[0].targetAuthor, "baku.studio")
        XCTAssertTrue(arrParsed.items[0].externalId.hasPrefix("ig_"))

        let wrappedJSON = """
        {
          "comments_media_comments": [
            {
              "string_map_data": {
                "Comment": { "value": "\(toMetaLatin1("Əla video alınıb"))" },
                "Media Owner": { "value": "tech.az" },
                "Time": { "timestamp": 1710000000 }
              }
            }
          ]
        }
        """
        let wrappedParsed = try InstagramExportParser.parse(jsonString: wrappedJSON)
        XCTAssertEqual(wrappedParsed.items.count, 1)
        XCTAssertEqual(wrappedParsed.items[0].commentText, "Əla video alınıb")
    }

    func testYouTubeTakeoutParserHandlesMultilineAndRichTextCSV() throws {
        let rich = #"{"runs":[{"text":"Birinci sətir\n"},{"text":"ikinci hissə"}]}"#.replacingOccurrences(of: "\"", with: "\"\"")
        let csv = """
        Comment ID,Channel ID,Comment Create Timestamp,Price,Parent Comment ID,Video ID,Comment Text
        UgxTest123,UC111,2024-05-01T12:00:00Z,0,,dQw4w9WgXcQ,"\(rich)"
        UgxTest456,UC111,2023-02-10T09:30:00Z,0,,abc123,"Normal, vergüllü şərh"
        """
        let parsed = try YouTubeTakeoutParser.parse(filename: "comments.csv", content: csv)
        XCTAssertEqual(parsed.items.count, 2)
        XCTAssertEqual(parsed.items[0].externalId, "UgxTest123")
        XCTAssertEqual(parsed.items[0].commentText, "Birinci sətir\nikinci hissə")
        XCTAssertEqual(
            parsed.items[0].targetUrl,
            "https://www.youtube.com/watch?v=dQw4w9WgXcQ&lc=UgxTest123"
        )
        XCTAssertEqual(parsed.items[1].commentText, "Normal, vergüllü şərh")
    }

    func testDatabaseDemoRiskQueueBackupAndExportFlow() {
        let db = CommentDatabase(dbPath: ":memory:")
        let seeded = db.seedDemoComments()
        XCTAssertEqual(seeded.inserted, 14)

        let statsBefore = db.getStats()
        XCTAssertEqual(statsBefore.total, 14)
        XCTAssertGreaterThan(statsBefore.riskCount, 0)

        let risky = db.listComments(riskOnly: true)
        XCTAssertGreaterThanOrEqual(risky.count, 2)

        let targetIds = risky.prefix(2).map(\.id)
        let queued = db.enqueueComments(targetIds)
        XCTAssertEqual(queued, 2)

        for id in targetIds {
            let backup = db.recordBackupAndMarkDeleted(id: id, mode: .dryRun)
            XCTAssertNotNil(backup)
        }

        let statsAfter = db.getStats()
        XCTAssertEqual(statsAfter.deleted, 2)
        XCTAssertEqual(statsAfter.backupCount, 2)

        let csv = db.exportBackupsCSV()
        XCTAssertTrue(csv.contains("comment_text"))
        XCTAssertTrue(csv.contains("dry_run"))

        let jsonStr = String(data: db.exportBackupsJSON(), encoding: .utf8) ?? ""
        XCTAssertTrue(jsonStr.contains("dry_run"))
    }

    func testDateRangeFilteringAndSortOrder() {
        let db = CommentDatabase(dbPath: ":memory:")
        db.seedDemoComments()

        let newest = db.listComments(sortOldestFirst: false)
        let oldest = db.listComments(sortOldestFirst: true)
        XCTAssertGreaterThan(newest.first?.commentedAt ?? .distantPast, oldest.first?.commentedAt ?? .distantFuture)

        let from2025 = AzDateFormatter.parseISO("2025-01-01T00:00:00Z")!
        let to2026 = AzDateFormatter.parseISO("2026-12-31T23:59:59Z")!
        let recent = db.listComments(fromDate: from2025, toDate: to2026)
        XCTAssertFalse(recent.isEmpty)
        XCTAssertTrue(recent.allSatisfy { ($0.commentedAt ?? .distantPast) >= from2025 && ($0.commentedAt ?? .distantFuture) <= to2026 })

        XCTAssertNotNil(AzDateFormatter.parseISO("Today"))
        XCTAssertNotNil(AzDateFormatter.parseISO("Yesterday"))
        XCTAssertNotNil(AzDateFormatter.parseISO("Dec 24"))
    }
}
