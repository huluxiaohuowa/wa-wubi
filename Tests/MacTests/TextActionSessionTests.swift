import AppKit
import XCTest
import WubiCore
@testable import WAWubi

final class TextActionSessionTests: XCTestCase {
    @MainActor
    private func button(_ title: String) throws -> NSButton {
        func buttons(_ view: NSView) -> [NSButton] {
            (view as? NSButton).map { [$0] } ?? view.subviews.flatMap(buttons)
        }
        let panel = try XCTUnwrap(NSApp.windows.first { $0 is TextActionPanel && $0.isVisible })
        return try XCTUnwrap(buttons(panel.contentView!).first { $0.title == title })
    }

    @MainActor
    private func fixture(request: @escaping (String, String, CloudPredictionConfiguration) async throws -> String,
                         current: @escaping () -> Bool = { true }) throws -> (TextActionSession, NSTextView) {
        _ = NSApplication.shared
        let view = NSTextView()
        view.string = "前文：请看 Figma 12。后文"
        let range = (view.string as NSString).range(of: "请看 Figma 12。")
        view.setSelectedRange(range)
        let client = TextActionClient(selectedRange: { view.selectedRange() }, text: { range in
            guard NSMaxRange(range) <= view.string.utf16.count else { return nil }
            return (view.string as NSString).substring(with: range)
        }, insert: { text, range in view.insertText(text, replacementRange: range) })
        var config = CloudPredictionConfiguration()
        config.accessMode = .manual
        config.protectedTerms = "Figma"
        config.baseURL = "http://127.0.0.1:1234/v1"
        config.model = "test"
        let transaction = try XCTUnwrap(TextEditTransaction(original: "请看 Figma 12。", range: range))
        let session = TextActionSession(action: .polish, transaction: transaction, target: client,
                                        config: config, currentConfiguration: { config }, request: request, isCurrent: current)
        session.open()
        return (session, view)
    }

    @MainActor
    func testPreviewSendsOnlyMaskedSelectionAndReplacesAndUndoesNativeText() async throws {
        var requests = 0
        let (session, editor) = try fixture { _, input, _ in
            requests += 1
            XCTAssertFalse(input.contains("前文"))
            XCTAssertFalse(input.contains("后文"))
            XCTAssertFalse(input.contains("Figma"))
            XCTAssertFalse(input.contains(" 12。"))
            return input.replacingOccurrences(of: "请看", with: "请查看")
        }
        defer { session.close() }
        if let directory = ProcessInfo.processInfo.environment["WAWUBI_TEST_ARTIFACT_DIR"],
           let panel = NSApp.windows.first(where: { $0 is TextActionPanel && $0.isVisible }),
           let view = panel.contentView {
            view.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: directory).appendingPathComponent("text-action-preview.png"))
        }
        XCTAssertEqual(requests, 0)
        XCTAssertFalse(try button("替换选中文字").isEnabled)
        try button("开始润色").performClick(nil)
        try await Task.sleep(nanoseconds: 30_000_000)
        XCTAssertEqual(requests, 1)
        XCTAssertEqual(editor.string, "前文：请看 Figma 12。后文")
        XCTAssertTrue(try button("替换选中文字").isEnabled)
        try button("替换选中文字").performClick(nil)
        XCTAssertEqual(editor.string, "前文：请查看 Figma 12。后文")
        XCTAssertTrue(session.canUndo)
        try button("撤销替换").performClick(nil)
        XCTAssertEqual(editor.string, "前文：请看 Figma 12。后文")
        XCTAssertFalse(session.canUndo)
    }

    @MainActor
    func testLateResultAfterEditingOrSwitchingFocusCannotReplace() async throws {
        var focused = true
        let (session, editor) = try fixture(request: { _, input, _ in
            try await Task.sleep(nanoseconds: 80_000_000)
            return input
        }, current: { focused })
        defer { session.close() }
        try button("开始润色").performClick(nil)
        editor.string = "用户的新文字"
        focused = false
        try await Task.sleep(nanoseconds: 250_000_000)
        XCTAssertFalse(try button("替换选中文字").isEnabled)
        XCTAssertFalse(try button("开始润色").isEnabled)
        XCTAssertEqual(editor.string, "用户的新文字")
    }

    @MainActor
    func testDamagedResultNeverModifiesText() async throws {
        let (session, editor) = try fixture { _, _, _ in "丢失了保护内容" }
        defer { session.close() }
        try button("开始润色").performClick(nil)
        try await Task.sleep(nanoseconds: 30_000_000)
        XCTAssertFalse(try button("替换选中文字").isEnabled)
        XCTAssertEqual(editor.string, "前文：请看 Figma 12。后文")
    }

    @MainActor
    func testUndoRefusesChangedResult() async throws {
        let (session, editor) = try fixture { _, input, _ in input.replacingOccurrences(of: "请看", with: "请查看") }
        defer { session.close() }
        try button("开始润色").performClick(nil)
        try await Task.sleep(nanoseconds: 30_000_000)
        try button("替换选中文字").performClick(nil)
        editor.insertText("新文字", replacementRange: editor.selectedRange())
        let changed = editor.string
        session.undo()
        XCTAssertEqual(editor.string, changed)
        XCTAssertFalse(session.canUndo)
    }

    @MainActor
    func testCancelInFlightRequestAndServiceFailurePreserveOriginal() async throws {
        let (session, editor) = try fixture { _, input, _ in
            try await Task.sleep(nanoseconds: 60_000_000)
            return input
        }
        try button("开始润色").performClick(nil)
        session.close()
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(editor.string, "前文：请看 Figma 12。后文")
        let (failed, failedEditor) = try fixture { _, _, _ in throw URLError(.notConnectedToInternet) }
        defer { failed.close() }
        try button("开始润色").performClick(nil)
        try await Task.sleep(nanoseconds: 30_000_000)
        XCTAssertFalse(try button("替换选中文字").isEnabled)
        XCTAssertEqual(failedEditor.string, "前文：请看 Figma 12。后文")
    }

    func testLegacyConfigurationAndManualGate() async throws {
        let legacy = Data(#"{"enabled":true,"baseURL":"","model":"","translationLanguage":"英语"}"#.utf8)
        let old = try JSONDecoder().decode(CloudPredictionConfiguration.self, from: legacy)
        XCTAssertEqual(old.access, .automatic)
        var config = old
        config.accessMode = .manual
        do {
            _ = try await CloudPrediction.suggestions(.init(pinyin: "nihao", candidates: [], precedingText: ""), config: config)
            XCTFail("Manual mode must reject automatic calls")
        } catch { XCTAssertTrue(error is CloudPredictionError) }
        do {
            _ = try await CloudPrediction.glosses(["你好"], config: config)
            XCTFail("Manual mode must reject automatic glosses")
        } catch { XCTAssertTrue(error is CloudPredictionError) }
    }
}
