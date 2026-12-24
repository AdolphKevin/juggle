import SwiftUI
import UniformTypeIdentifiers
import JuggleHooks
import JuggleSound

/// 独立的设置窗口。改了立刻生效，没有“保存”。
struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var hotKey: HotKey

    @AppStorage(Chime.key(.focusEnd)) private var focusTone = Chime.standard(.focusEnd).rawValue
    @AppStorage(Chime.key(.restEnd)) private var restTone = Chime.standard(.restEnd).rawValue
    @SwiftUI.State private var soundError: String?
    @AppStorage(Chime.volumeKey) private var volume = Chime.defaultVolume
    @SwiftUI.State private var agents = AgentTarget.all.filter(\.exists)
    @SwiftUI.State private var installed = Set(AgentTarget.all.filter(\.isInstalled).map(\.id))
    @SwiftUI.State private var agentError: String?
    @SwiftUI.State private var copied = false
    @SwiftUI.State private var terminal = Launcher.choice
    private let terminals = Launcher.choices

    static let howToTake = """
    ## Juggle 任务

    用户让你从 Juggle 里取任务时，执行：

        J="$HOME/Library/Application Support/Juggle/bin/juggle"
        "$J" tasks                     # 这个项目有哪些等着取的子任务
        "$J" take 编号                  # 领取一个，按它输出的交代去做
        "$J" suggest 编号 "子任务名"     # 发现还有该做的，提个建议，由用户决定

    一次只领一个。做完就停下来等用户验收，不要自己接着领下一个。
    """

    var body: some View {
        Form {
            Section {
                minutes("专注", model.state.workMinutes, step: 5, max: 120) { v in model.act { $0.setLengths(work: v, rest: model.state.restMinutes) } }
                minutes("休息", model.state.restMinutes, step: 1, max: 60) { v in model.act { $0.setLengths(work: model.state.workMinutes, rest: v) } }
            } header: { Text("每轮时长") } footer: { note("正在计的这一轮不受影响") }

            Section("时间到之后") {
                Picker("时间到之后", selection: Binding(get: { model.state.autoEnd }, set: { on in model.act { $0.setAutoEnd(on, now: Date()) } })) {
                    Text("继续计时，等我手动结束").tag(false)
                    Text("自动结束，开始休息").tag(true)
                }
                .pickerStyle(.radioGroup).labelsHidden()
            }

            Section {
                tone("时间到", .focusEnd, focusTone)
                tone("休息结束", .restEnd, restTone)
                LabeledContent("音量") {
                    HStack(spacing: 8) {
                        // 松手就响一声，边调边听
                        Slider(value: $volume, in: 0...1) { editing in if !editing { Chime.play(.focusEnd, preview: true) } }.frame(width: 160)
                        Text(volume < 0.005 ? "静音" : "\(Int((volume * 100).rounded()))%")
                            .monospacedDigit().foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
                    }
                }
            } header: { Text("提示音") } footer: { note(soundError ?? "实际响度还受系统音量影响") }

            Section {
                LabeledContent("新建任务、完成并返回") {
                    HStack(spacing: 8) {
                        if hotKey.current != .standard && !hotKey.recording {
                            Button("恢复 \(Shortcut.standard.label)") { hotKey.set(.standard) }.buttonStyle(.link)
                        }
                        Button { hotKey.recording ? hotKey.stopRecording() : hotKey.startRecording() } label: {
                            Text(hotKey.recording ? "请按组合键…" : hotKey.current.label).frame(minWidth: 76)
                        }
                    }
                }
            } header: { Text("快捷键") } footer: {
                note(hotKey.problem ?? (hotKey.recording ? "按下你想用的组合键，按 Esc 取消" : "点一下再按键，就能换成任意组合"))
            }

            if !agents.isEmpty {
                Section {
                    ForEach(agents) { t in
                        Toggle(isOn: Binding(get: { installed.contains(t.id) }, set: { set(t, $0) })) {
                            Text(t.title)
                            if t.needsTrust && installed.contains(t.id) {
                                Text("首次接入要在 \(t.title) 里输入 /hooks，信任 Juggle 的两条 hook")
                            }
                        }
                    }
                } header: { Text("接入 Agent") } footer: {
                    note(agentError ?? "接入后，在 Agent 里说话会自动切换专注，它停下来会显示“等你处理”。关掉只移除 Juggle 加的 hook。")
                }

                Section {
                    Picker("在哪里打开对话", selection: $terminal) {
                        ForEach(terminals, id: \.id) { Text($0.title).tag($0.id) }
                    }
                    .onChange(of: terminal) { UserDefaults.standard.set(terminal, forKey: Launcher.choiceKey) }
                } footer: { note("列出的是系统登记的终端。用别的终端，就选“只复制命令”，粘贴过去执行。") }

                Section {
                    LabeledContent("让 Agent 自己来取任务") {
                        Button(copied ? "已复制" : "复制说明") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(Self.howToTake, forType: .string)
                            copied = true
                        }
                    }
                } footer: { note("贴到 CLAUDE.md 或 AGENTS.md。它只看得到你放着等它来取的子任务，做完一个就停下。") }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .onDisappear { hotKey.stopRecording() }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(.secondary)
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func tone(_ title: String, _ moment: Tone.Moment, _ chosen: String) -> some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                Picker(title, selection: Binding(get: { chosen }, set: { pick($0, moment) })) {
                    ForEach(Tone.allCases) { Text($0.title).tag($0.rawValue) }
                    if let name = Chime.fileName(moment) { Divider(); Text(name).tag(Chime.fileChoice) }
                    Divider()
                    Text("选自己的音频…").tag("open")
                }
                .labelsHidden().fixedSize()
                Button("试听") { Chime.play(moment, preview: true) }
            }
        }
    }

    /// 选了就响一声，不用再点试听
    private func pick(_ id: String, _ moment: Tone.Moment) {
        soundError = nil
        if id == "open" {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.audio]
            panel.message = "选一段音频，最多响 15 秒"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            do { try Chime.use(url, moment) } catch { soundError = error.localizedDescription; return }
        } else {
            Chime.choose(id, moment)
        }
        Chime.play(moment, preview: true)
    }

    private func minutes(_ title: String, _ value: Double, step: Double, max: Double, _ set: @escaping (Double) -> Void) -> some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                Text(value < 1 ? "\(Int(value * 60)) 秒" : "\(Int(value)) 分钟").monospacedDigit()
                Stepper(title) {
                    set(Swift.min(max, (value / step).rounded(.down) * step + step))
                } onDecrement: {
                    set(Swift.max(step, (value / step).rounded(.up) * step - step))
                }
                .labelsHidden()
            }
        }
    }

    private func set(_ t: AgentTarget, _ on: Bool) {
        do {
            try on ? t.install() : t.uninstall()
            agentError = nil
        } catch {
            agentError = "没有成功，\(t.title) 的配置没有改动：\(error.localizedDescription)"
        }
        installed = Set(AgentTarget.all.filter(\.isInstalled).map(\.id))
    }
}
