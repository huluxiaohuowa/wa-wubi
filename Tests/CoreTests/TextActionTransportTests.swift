import XCTest
@testable import WubiCore

/// Run through script/test_text_action_transport.py; no external service or credential is used.
final class TextActionTransportTests: XCTestCase {
    func testOpenAITransportPreservesProtectedSelectionAndRejectsIncompleteResponses() async throws {
        guard let base = ProcessInfo.processInfo.environment["WAWUBI_TEST_SERVER"],
              let endpoint = CloudCandidateService.endpoint(for: base) else { throw XCTSkip("Local transport fixture not running") }
        let source = "请看 Figma 12。"
        let protected = ProtectedText(source, terms: ["Figma"])
        let result = try await CloudCandidateService.complete(instruction: TextAction.polish.instruction(language: "英语"),
            input: protected.text, endpoint: endpoint, model: "echo", key: "", maxTokens: 4096, outputLimit: 12000)
        XCTAssertEqual(try protected.restore(result), "请查看 Figma 12。")
        for model in ["truncated", "too-long", "failure"] {
            do {
                _ = try await CloudCandidateService.complete(instruction: "test", input: "test", endpoint: endpoint,
                                                             model: model, key: "")
                XCTFail("Expected rejection for " + model)
            } catch { XCTAssertTrue(error is CloudCandidateService.Failure) }
        }
    }
}
