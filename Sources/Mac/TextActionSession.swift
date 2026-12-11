import AppKit
import InputMethodKit
import WubiCore

struct TextActionClient {
    var selectedRange: () -> NSRange
    var text: (NSRange) -> String?
    var insert: (String, NSRange) -> Void

    init(_ target: IMKTextInput) {
        selectedRange = { target.selectedRange() }
        text = { target.attributedSubstring(from: $0)?.string }
        insert = { target.insertText($0, replacementRange: $1) }
    }

    init(selectedRange: @escaping () -> NSRange, text: @escaping (NSRange) -> String?,
         insert: @escaping (String, NSRange) -> Void) {
        self.selectedRange = selectedRange
        self.text = text
        self.insert = insert
    }
}

/// One selection, one request, one guarded replacement. It never activates or pastes into another app.
final class TextActionSession {
    private let panel: TextActionPanel
    private let target: TextActionClient
    private let config: CloudPredictionConfiguration
    private let action: TextAction
    private let currentConfiguration: () -> CloudPredictionConfiguration
    private let request: (String, String, CloudPredictionConfiguration) async throws -> String
    private let isCurrent: () -> Bool
    private var transaction: TextEditTransaction
    private var task: Task<Void, Never>?
    private var timer: Timer?
    private var valid = true
    private var started = false
    private var output: String?

    init(action: TextAction, transaction: TextEditTransaction, target: TextActionClient,
         config: CloudPredictionConfiguration,
         currentConfiguration: @escaping () -> CloudPredictionConfiguration = { .current },
         request: @escaping (String, String, CloudPredictionConfiguration) async throws -> String = {
             try await CloudPrediction.complete(instruction: $0, input: $1, config: $2, maxTokens: 4096, outputLimit: 12000)
         }, onClose: @escaping () -> Void = {}, isCurrent: @escaping () -> Bool) {
        self.action = action
        self.transaction = transaction
        self.target = target
        self.config = config
        self.isCurrent = isCurrent
        self.currentConfiguration = currentConfiguration
        self.request = request
        panel = TextActionPanel(title: action.title, original: transaction.original,
                                route: config.endpoint?.host ?? "所选服务商")
        panel.onStart = { [weak self] in self?.start() }
        panel.onReplace = { [weak self] in self?.replace() }
        panel.onUndo = { [weak self] in self?.undo() }
        panel.onClose = { [weak self] in
            self?.invalidate("已关闭。")
            onClose()
        }
    }

    deinit { task?.cancel(); timer?.invalidate() }

    func open() {
        panel.orderFrontRegardless()
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self else { return }
            if !self.canEdit { self.invalidate("输入焦点、选区、文字或服务设置已改变。已停止替换，请重新选择文字。") }
        }
    }

    private var canEdit: Bool {
        guard valid, isCurrent(), currentConfiguration() == config else { return false }
        let selection = target.selectedRange()
        if transaction.replacement != nil {
            return transaction.canUndo(selection: selection,
                                       text: target.text(transaction.replacementRange))
        }
        return transaction.canReplace(selection: selection, text: target.text(transaction.range))
    }

    var canUndo: Bool { transaction.replacement != nil && canEdit }

    private func start() {
        guard !started, canEdit else { return }
        started = true
        panel.processing()
        let protected = ProtectedText(transaction.original, terms: ProtectedText.terms(from: config.protectedTerms ?? ""))
        task = Task { @MainActor [weak self, config, action, request] in
            do {
                try Task.checkCancellation()
                let response = try await request(action.instruction(language: config.translationLanguage), protected.text, config)
                let result = try protected.restore(response)
                guard !Task.isCancelled, let self, self.canEdit else { return }
                self.output = result
                self.panel.show(result)
            } catch {
                guard !Task.isCancelled, let self, self.canEdit else { return }
                self.invalidate(error.localizedDescription + " 原文未修改，请关闭后重试。")
            }
        }
    }

    private func replace() {
        guard canEdit, transaction.replacement == nil, let output, !output.isEmpty else {
            invalidate("原文或选区已改变，未执行替换。")
            return
        }
        target.insert(output, transaction.range)
        transaction.didReplace(with: output)
        guard canEdit else {
            invalidate("当前应用未确认替换结果。请检查原文；可复制结果自行粘贴，并使用该应用的撤销。")
            return
        }
        panel.replaced()
    }

    func undo() {
        guard canUndo else {
            invalidate("文字或光标已改变，未执行撤销。请使用原应用的撤销功能。")
            return
        }
        target.insert(transaction.original, transaction.replacementRange)
        if target.text(transaction.range) == transaction.original {
            invalidate("已恢复原文。")
        } else {
            invalidate("当前应用未确认撤销结果，请检查原文并使用该应用的撤销功能。")
        }
    }

    func invalidate(_ message: String = "输入焦点或文字已改变，已取消处理与替换。") {
        guard valid else { return }
        valid = false
        task?.cancel()
        task = nil
        timer?.invalidate()
        timer = nil
        panel.invalidate(message)
    }

    func close() { invalidate(); panel.close() }
}
