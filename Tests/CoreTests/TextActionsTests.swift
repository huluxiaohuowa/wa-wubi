import XCTest
@testable import WubiCore

final class TextActionsTests: XCTestCase {
    func testManualModeNeverEnablesAutomaticRequestsAndMigratesLegacyChoice() {
        XCTAssertTrue(TextServiceAccess.manual.allowsManual)
        XCTAssertFalse(TextServiceAccess.manual.allowsAutomatic)
        XCTAssertFalse(TextServiceAccess.off.allowsManual)
        XCTAssertFalse(TextServiceAccess.off.allowsAutomatic)
        XCTAssertEqual(TextServiceAccess.resolve(nil, legacyEnabled: true), .automatic)
        XCTAssertEqual(TextServiceAccess.resolve(nil, legacyEnabled: false), .off)
        XCTAssertEqual(TextServiceAccess.resolve(.manual, legacyEnabled: true), .manual)
    }

    func testProtectedContentRoundTripsWithoutBeingSent() throws {
        let source = "请看 Figma 和 Figma：API v1.2，预算 1,234.50。\n`let a = 12` https://example.com/a?q=2 test@example.com /tmp/file.txt"
        let protected = ProtectedText(source, terms: ["Figma"])
        for value in ["Figma", "API", "1,234.50", "https://example.com", "test@example.com", "let a", "/tmp/file.txt"] {
            XCTAssertFalse(protected.text.contains(value), value)
        }
        XCTAssertEqual(try protected.restore(protected.text), source)
        XCTAssertEqual(try protected.restore(protected.text.replacingOccurrences(of: "请看", with: "请查看")),
                       source.replacingOccurrences(of: "请看", with: "请查看"))
    }

    func testDamagedDuplicatedAndMissingProtectedSpansAreRejected() {
        let protected = ProtectedText("Figma", terms: ["Figma"])
        XCTAssertThrowsError(try protected.restore("设计工具"))
        XCTAssertThrowsError(try protected.restore(protected.text + protected.text))
        XCTAssertThrowsError(try protected.restore(protected.text.replacingOccurrences(of: "_END", with: "_end")))
        XCTAssertThrowsError(try protected.restore(protected.text + protected.text.replacingOccurrences(of: "0_END", with: "999_END")))
    }

    func testTermsAreCaseSensitiveWholeASCIIWordsAndOverlapsArePreserved() throws {
        let source = "app happy App WA 五笔 WA 五笔专业版 `Figma API 12`"
        let protected = ProtectedText(source, terms: ["app", "WA 五笔", "WA 五笔专业版", "Figma"])
        XCTAssertTrue(protected.text.contains("happy App"))
        XCTAssertFalse(protected.text.contains("专业版"))
        XCTAssertEqual(try protected.restore(protected.text), source)
        XCTAssertEqual(ProtectedText.terms(from: " Figma \n\nAPI\nFigma\n"), ["Figma", "API"])
    }

    func testUTF16SelectionReplacementAndUndoRejectChangedTextOrCaret() throws {
        let original = "你好🌏"
        let range = NSRange(location: 7, length: original.utf16.count)
        var transaction = try XCTUnwrap(TextEditTransaction(original: original, range: range))
        XCTAssertTrue(transaction.canReplace(selection: range, text: original))
        XCTAssertFalse(transaction.canReplace(selection: NSRange(location: 8, length: range.length), text: original))
        XCTAssertFalse(transaction.canReplace(selection: range, text: "你好世界"))
        transaction.didReplace(with: "Hello 🌏")
        XCTAssertFalse(transaction.canReplace(selection: range, text: original))
        XCTAssertEqual(transaction.replacementRange.length, 8)
        XCTAssertTrue(transaction.canUndo(selection: NSRange(location: 15, length: 0), text: "Hello 🌏"))
        XCTAssertTrue(transaction.canUndo(selection: transaction.replacementRange, text: "Hello 🌏"))
        XCTAssertFalse(transaction.canUndo(selection: NSRange(location: 14, length: 0), text: "Hello 🌏"))
        XCTAssertFalse(transaction.canUndo(selection: transaction.replacementRange, text: "Hello 🌍"))
    }

    func testInvalidSelectionDoesNotCreateTransaction() {
        XCTAssertNil(TextEditTransaction(original: "x", range: NSRange(location: NSNotFound, length: 1)))
        XCTAssertNil(TextEditTransaction(original: "🌏", range: NSRange(location: 0, length: 1)))
        XCTAssertNil(TextEditTransaction(original: " ", range: NSRange(location: 0, length: 1)))
        XCTAssertNil(TextEditTransaction(original: String(repeating: "x", count: 1501), range: NSRange(location: 0, length: 1501)))
    }
}
