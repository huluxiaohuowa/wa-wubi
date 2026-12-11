import SwiftUI
import WubiCore

struct CloudPredictionSettings: View {
    private static let languages = ["英语", "日语", "韩语", "法语", "德语", "西班牙语", "越南语",
                                    "俄语", "意大利语", "葡萄牙语", "泰语", "阿拉伯语"]

    @State private var config = CloudPredictionConfiguration.current
    @State private var previousLanguage = CloudPredictionConfiguration.current.translationLanguage
    @State private var keyOrigin = CloudPredictionConfiguration.current.credentialOrigin
    @State private var key = CloudPredictionConfiguration.current.credentialOrigin
        .map { CloudPredictionKeychain.read(origin: $0) } ?? ""
    @State private var status = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("文字服务", selection: Binding(
                get: { config.access },
                set: { config.accessMode = $0; config.enabled = $0.allowsAutomatic }
            )) {
                Text("关闭").tag(TextServiceAccess.off)
                Text("仅手动").tag(TextServiceAccess.manual)
                Text("手动与自动").tag(TextServiceAccess.automatic)
            }.pickerStyle(.segmented)
            Text("默认关闭。「仅手动」可使用问字、润色和翻译，不自动发送候选或输入上下文。「手动与自动」还会在停顿时发送候选及本输入框内刚上屏的文字。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("API 基础地址（OpenAI 兼容）", text: $config.baseURL)
            TextField("模型 ID", text: $config.model)
            SecureField("API Key（服务商需要时填写）", text: $key)
            Picker("翻译目标语言", selection: $config.translationLanguage) {
                ForEach(Self.languages, id: \.self) { language in
                    Text(language).tag(language)
                }
                if !Self.languages.contains(previousLanguage), !previousLanguage.isEmpty {
                    Text(previousLanguage).tag(previousLanguage)
                }
            }
            .pickerStyle(.menu)
            Toggle("为语言学习提供云端译词", isOn: Binding(
                get: { config.showsGlosses ?? false }, set: { config.showsGlosses = $0 }
            ))
            .disabled(!config.access.allowsAutomatic)
            Text("仅「手动与自动」模式会发送缺少释义的候选。离线英语释义不受影响。")
                .font(.callout)
                .foregroundStyle(.secondary)
            Text("保护术语（每行一项，保持原样及大小写）")
            TextEditor(text: Binding(get: { config.protectedTerms ?? "" }, set: { config.protectedTerms = $0 }))
                .font(.system(size: 13, design: .monospaced))
                .frame(height: 65)
                .border(Color.secondary.opacity(0.25))
                .accessibilityLabel("保护术语")
            Text("润色和翻译会在本地保护术语、数字、网址及反引号代码；结果校验通过后才允许替换。术语仅存本机，最多 200 项。")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("保存设置", action: save)
                Text(status).font(.callout).foregroundStyle(.secondary)
            }
            Text("问字、润色和翻译入口在输入法菜单。结果先预览再替换，可撤销。API Key 存在本机钥匙串。")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .onChange(of: config.credentialOrigin) { origin in
            keyOrigin = origin
            key = origin.map { CloudPredictionKeychain.read(origin: $0) } ?? ""
        }
        .onAppear {
            if config.translationLanguage.isEmpty { config.translationLanguage = "英语" }
        }
    }

    private func save() {
        config.baseURL = config.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        config.model = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
        config.translationLanguage = config.translationLanguage.trimmingCharacters(in: .whitespacesAndNewlines)
        key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let savedKey = keyOrigin == config.credentialOrigin ? key :
                config.credentialOrigin.map { CloudPredictionKeychain.read(origin: $0) } ?? ""
            try config.save(key: savedKey)
            status = "已保存"
        } catch {
            status = error.localizedDescription
        }
    }
}
