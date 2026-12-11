import AppKit

/// A nonactivating panel keeps the originating application's selection and IMK client intact.
final class TextActionPanel: NSPanel, NSWindowDelegate {
    var onStart: (() -> Void)?
    var onReplace: (() -> Void)?
    var onUndo: (() -> Void)?
    var onClose: (() -> Void)?
    private let status = NSTextField(wrappingLabelWithString: "")
    private let result: NSTextView
    private let start = NSButton(title: "开始处理", target: nil, action: nil)
    private let replace = NSButton(title: "替换选中文字", target: nil, action: nil)
    private let undo = NSButton(title: "撤销替换", target: nil, action: nil)
    private let copy = NSButton(title: "复制结果", target: nil, action: nil)

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(title: String, original: String, route: String) {
        let output = Self.textArea("")
        result = output.documentView as! NSTextView
        super.init(contentRect: NSRect(x: 0, y: 0, width: 570, height: 500),
                   styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
        self.title = title + " · WA 五笔"
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .floating
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        delegate = self
        let originalArea = Self.textArea(original)
        status.font = .systemFont(ofSize: 12)
        status.textColor = .secondaryLabelColor
        status.stringValue = "只发送以上选中文字（保护内容以占位符代替）至 \(route)。不发送周围文字。点击开始\(title)后处理；确认前不修改原文。"
        start.title = "开始" + title
        for (button, selector) in [(start, #selector(begin)), (replace, #selector(applyResult)),
                                    (undo, #selector(undoResult)), (copy, #selector(copyResult))] {
            button.target = self
            button.action = selector
            button.bezelStyle = .rounded
        }
        replace.isEnabled = false
        undo.isEnabled = false
        copy.isEnabled = false
        let cancel = NSButton(title: "关闭", target: self, action: #selector(dismiss))
        cancel.bezelStyle = .rounded
        let buttons = NSStackView(views: [start, copy, replace, undo, cancel])
        buttons.orientation = .horizontal
        buttons.spacing = 8
        let stack = NSStackView(views: [NSTextField(labelWithString: "原文"), originalArea,
                                       NSTextField(labelWithString: "结果预览"), output, status, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView!.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: contentView!.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: contentView!.trailingAnchor, constant: -18),
            stack.topAnchor.constraint(equalTo: contentView!.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: contentView!.bottomAnchor, constant: -16),
            originalArea.widthAnchor.constraint(equalTo: stack.widthAnchor),
            output.widthAnchor.constraint(equalTo: stack.widthAnchor),
            originalArea.heightAnchor.constraint(equalToConstant: 130),
            output.heightAnchor.constraint(greaterThanOrEqualToConstant: 140),
            status.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        center()
    }

    private static func textArea(_ text: String) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let view = scroll.documentView as! NSTextView
        view.isEditable = false
        view.isSelectable = false
        view.string = text
        view.font = .systemFont(ofSize: 14)
        view.textContainerInset = NSSize(width: 8, height: 8)
        scroll.borderType = .bezelBorder
        return scroll
    }

    func processing() {
        start.isEnabled = false
        status.stringValue = "正在处理…可随时关闭。继续输入、移动选区或切换输入框将取消替换。"
    }
    func show(_ text: String) {
        result.string = text
        copy.isEnabled = true
        replace.isEnabled = true
        status.stringValue = "请核对结果，点击「替换选中文字」应用；关闭则保留原文。"
    }
    func replaced() {
        replace.isEnabled = false
        undo.isEnabled = true
        status.stringValue = "已替换。继续输入前可点击「撤销替换」，或使用输入法菜单中的同名操作。"
    }
    func invalidate(_ message: String) {
        start.isEnabled = false
        replace.isEnabled = false
        undo.isEnabled = false
        status.stringValue = message
    }
    @objc private func begin() { onStart?() }
    @objc private func applyResult() { onReplace?() }
    @objc private func undoResult() { onUndo?() }
    @objc private func copyResult() {
        guard !result.string.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(result.string, forType: .string)
    }
    @objc private func dismiss() { close() }
    func windowWillClose(_ notification: Notification) { onClose?() }
}
