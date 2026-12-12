import XCTest
@testable import HeadroomCore

@MainActor
final class LocalizationTests: XCTestCase {
    private func projectLocalesURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // HeadroomTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // Headroom root
            .appendingPathComponent("locales")
    }

    func testEnglishAndFrenchKeyParity() {
        let l10n = L10n(customLocalesDirectory: projectLocalesURL())
        let enKeys = l10n.allKeys(for: "en")
        let frKeys = l10n.allKeys(for: "fr")

        XCTAssertFalse(enKeys.isEmpty, "English locale table should not be empty")
        XCTAssertEqual(enKeys, frKeys, "EN and FR locale keys must match exactly")

        for key in enKeys {
            let enVal = l10n.rawValue(for: key, code: "en") ?? ""
            let frVal = l10n.rawValue(for: key, code: "fr") ?? ""
            XCTAssertFalse(enVal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty EN value for \(key)")
            XCTAssertFalse(frVal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty FR value for \(key)")
            XCTAssertFalse(enVal.contains("\u{2014}"), "Em dash found in EN key \(key)")
            XCTAssertFalse(frVal.contains("\u{2014}"), "Em dash found in FR key \(key)")

            XCTAssertEqual(
                extractPlaceholders(enVal),
                extractPlaceholders(frVal),
                "Placeholder mismatch between EN and FR for key \(key)"
            )
        }
    }

    func testPluralizationAndFormatting() {
        let l10n = L10n(customLocalesDirectory: projectLocalesURL())

        l10n.setLanguage(.en)
        XCTAssertEqual(l10n.plural("processes.count", count: 0), "No user processes")
        XCTAssertEqual(l10n.plural("processes.count", count: 1), "1 process")
        XCTAssertEqual(l10n.plural("processes.count", count: 5), "5 processes")
        XCTAssertEqual(l10n.formatWholeGB(24 * 1_073_741_824), "24 GB")

        l10n.setLanguage(.fr)
        XCTAssertEqual(l10n.plural("processes.count", count: 0), "Aucun processus utilisateur")
        XCTAssertEqual(l10n.plural("processes.count", count: 1), "1 processus")
        XCTAssertEqual(l10n.plural("processes.count", count: 5), "5 processus")
        XCTAssertEqual(l10n.formatWholeGB(24 * 1_073_741_824), "24 Go")
    }

    private func extractPlaceholders(_ text: String) -> Set<String> {
        guard let regex = try? NSRegularExpression(pattern: "\\{[a-zA-Z0-9_]+\\}") else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        let matches = regex.matches(in: text, range: range)
        return Set(matches.compactMap { Range($0.range, in: text).map { String(text[$0]) } })
    }
}
