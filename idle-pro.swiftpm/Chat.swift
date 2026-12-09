import SwiftUI
import UIKit

// MARK: - Claude in the app (like the Chat of VS Code): a panel on the right that talks to Claude
// through the Anthropic API with your own key (kept in the Keychain). In Ask mode Claude can read
// the files; in Agent mode it can also write and edit them and run code to check its work.

enum ChatMode: String, CaseIterable, Identifiable {
    case ask = "Ask", agent = "Agent"
    var id: String { rawValue }
    var detail: String {
        self == .ask ? "Answers and explains: it can read your files" : "Edits files and runs code to check its work"
    }
}

struct ChatModel: Identifiable, Hashable {
    let id: String
    let name: String
    let detail: String
    static let all = [
        ChatModel(id: "claude-sonnet-5-5", name: "Claude Sonnet 5.5", detail: "Fast and smart: the best for coding"),
        ChatModel(id: "claude-opus-5-5", name: "Claude Opus 5.5", detail: "The most capable, for hard problems"),
        ChatModel(id: "claude-haiku-5-5", name: "Claude Haiku 5.5", detail: "The quickest and cheapest"),
    ]
}

struct ChatToolCall: Equatable {
    enum Status: Equatable { case running, done, failed }
    let id: String
    let name: String
    var title: String
    var status: Status = .running
    var detail = ""
    var undo: ChatUndo?
    var undone = false
}

// what a file was before Claude changed it (nil = it didn't exist)
struct ChatUndo: Equatable {
    let path: String
    let before: String?
}

struct ChatBlock: Identifiable, Equatable {
    let id = UUID()
    var text: String?
    var tool: ChatToolCall?
}

struct ChatMessage: Identifiable, Equatable {
    enum Role { case user, assistant }
    let id = UUID()
    let role: Role
    var blocks: [ChatBlock] = []
    var error: String?
    var context: String?             // the file attached to a question
}

@MainActor
final class ChatStore: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var busy = false {
        didSet { if busy != oldValue { ClaudeActivity.shared.setThinking(busy) } }
    }
    @Published var mode: ChatMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "chat.mode") }
    }
    @Published var model: String {
        didSet { UserDefaults.standard.set(model, forKey: "chat.model") }
    }
    @Published var includeFile: Bool {
        didSet { UserDefaults.standard.set(includeFile, forKey: "chat.includeFile") }
    }
    @Published private(set) var hasKey: Bool
    // where you talk to Claude: in the Claude app (connector, with your subscription) or here (API key)
    enum Source: String { case app, api }
    @Published var source: Source {
        didSet { UserDefaults.standard.set(source.rawValue, forKey: "chat.source") }
    }
    var showConnector: Bool {
        get { source == .app }
        set { source = newValue ? .app : .api }
    }
    @Published var attachment: ChatAttachment?       // something added to the next question (a browser page…)

    // what Claude can do in the folder (shared with the Claude app connector)
    let tools = AgentTools()
    weak var ws: Workspace? { didSet { tools.ws = ws } }
    weak var py: PythonRunner? { didSet { tools.py = py } }
    weak var editor: EditorController? { didSet { tools.editor = editor } }
    // runs a file like the Run button and gives back what it printed (set by the window)
    var runFile: ((String, @escaping (String) -> Void) -> Void)? { didSet { tools.runFile = runFile } }

    private var api: [[String: Any]] = []        // the conversation as the API wants it
    private var sendBase = 0                     // where the last question started in it
    private var task: Task<Void, Never>?
    private static let keyAccount = "anthropic.apiKey"

    init() {
        LaunchGuard.mark("Chat")
        let d = UserDefaults.standard
        mode = ChatMode(rawValue: d.string(forKey: "chat.mode") ?? "") ?? .agent
        let m = d.string(forKey: "chat.model") ?? ChatModel.all[0].id
        model = ChatModel.all.contains { $0.id == m } ? m : ChatModel.all[0].id
        includeFile = d.object(forKey: "chat.includeFile") as? Bool ?? true
        let key = Keychain.read(ChatStore.keyAccount) != nil
        hasKey = key
        if let s = Source(rawValue: d.string(forKey: "chat.source") ?? "") {
            source = s
        } else {
            source = d.bool(forKey: "bridge.enabled") || !key ? .app : .api
        }
    }

    var modelName: String { ChatModel.all.first { $0.id == model }?.name ?? model }

    func setKey(_ k: String) {
        let t = k.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { Keychain.delete(ChatStore.keyAccount) } else { Keychain.write(t, ChatStore.keyAccount) }
        hasKey = !t.isEmpty
    }

    func attach(_ label: String, _ text: String) {
        attachment = ChatAttachment(label: label, text: text)
        showConnector = false
    }

    func newChat() {
        stop()
        messages = []
        api = []
    }

    func stop() {
        task?.cancel()
        task = nil
        busy = false
        for i in messages.indices {
            for j in messages[i].blocks.indices where messages[i].blocks[j].tool?.status == .running {
                messages[i].blocks[j].tool?.status = .failed
            }
        }
    }

    // MARK: Sending

    func send(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        guard let key = Keychain.read(ChatStore.keyAccount) else { hasKey = false; return }
        var userText = text
        var ctx: String?
        if includeFile, let ws = ws, let n = ws.activeName, Workspace.isText(n) {
            let content = String(ws.content(of: n).prefix(60_000))
            var extra = "\n\n<current_file path=\"\(n)\">\n\(content)\n</current_file>"
            if let sel = selectedText(), !sel.isEmpty {
                extra += "\n<selection>\n\(sel.prefix(8000))\n</selection>"
            }
            userText += extra
            ctx = Workspace.displayName(n)
        }
        if let a = attachment {
            userText += "\n\n<attachment name=\"\(a.label)\">\n\(a.text.prefix(60_000))\n</attachment>"
            ctx = (ctx.map { $0 + " + " } ?? "") + a.label
            attachment = nil
        }
        if let py = py, let err = py.errorMessage, let f = py.errorFile {
            userText += "\n\n<last_error file=\"\(f)\" line=\"\(py.errorLine ?? 0)\">\(err)</last_error>"
        }
        messages.append(ChatMessage(role: .user, blocks: [ChatBlock(text: text)], context: ctx))
        var content: [[String: Any]] = []
        // a conversation stopped in the middle: its unfinished tools are closed, or the API refuses it
        if let last = api.last, (last["role"] as? String) == "user" { api.removeLast() }
        if let last = api.last, (last["role"] as? String) == "assistant",
           let blocks = last["content"] as? [[String: Any]] {
            for b in blocks where (b["type"] as? String) == "tool_use" {
                content.append(["type": "tool_result", "tool_use_id": b["id"] as? String ?? "",
                                "content": "Stopped by the user.", "is_error": true])
            }
        }
        content.append(["type": "text", "text": userText])
        sendBase = api.count
        api.append(["role": "user", "content": content])
        busy = true
        Perf.phase = "Claude is answering"
        task = Task { [weak self] in await self?.loop(key: key) }
    }

    private func selectedText() -> String? {
        guard let tv = editor?.textView, let r = tv.selectedTextRange, !r.isEmpty else { return nil }
        return tv.text(in: r)
    }

    private var systemPrompt: String {
        let ws = self.ws
        let files = (ws?.names ?? []).prefix(300).joined(separator: "\n")
        var s = """
        You are Claude, the AI assistant inside Idle Pro, a code editor for iPad that looks and works like VS Code.
        Python runs in Pyodide (CPython compiled to WebAssembly, version \(PythonStore.shared.active.python)): \
        input() works, files are read and written in the open folder, pure-Python packages can be installed from PyPI, \
        numpy/pandas/matplotlib and the other Pyodide packages are available. There are no subprocesses and no raw sockets.
        The editor can also run JavaScript files (.js) and SQL files (SQLite), and Jupyter notebooks (.ipynb).
        The user is often a student: explain clearly and simply, and answer in the language the user writes in.
        Be concise. Use Markdown; put code in fenced blocks with the language.
        Open folder: "\(ws?.folderTitle ?? "")". Its files:
        \(files)
        """
        if mode == .agent {
            s += """

            You are in Agent mode: change the files with the tools instead of pasting whole files in the chat. \
            Prefer edit_file for small changes. After changing code, run it (run_file or run_python) to check it \
            works when that makes sense, and fix what fails. Don't run programs that wait for input() unless the \
            user asked. When you're done, say briefly what you changed.
            """
        } else {
            s += "\n\nYou are in Ask mode: you can read files, but not change them. Show code in the chat."
        }
        return s
    }

    // MARK: The conversation loop: stream an answer, run its tools, send back the results…

    private func loop(key: String) async {
        messages.append(ChatMessage(role: .assistant))
        defer {
            busy = false
            task = nil
        }
        for _ in 0..<25 {
            if Task.isCancelled { return }
            do {
                let (content, stop) = try await stream(key: key)
                api.append(["role": "assistant", "content": content])
                guard stop == "tool_use" else { return }
                var results: [[String: Any]] = []
                for block in content where (block["type"] as? String) == "tool_use" {
                    if Task.isCancelled { return }
                    let id = block["id"] as? String ?? ""
                    let name = block["name"] as? String ?? ""
                    let input = block["input"] as? [String: Any] ?? [:]
                    let (out, failed) = await runTool(id: id, name: name, input: input)
                    var r: [String: Any] = ["type": "tool_result", "tool_use_id": id, "content": out]
                    if failed { r["is_error"] = true }
                    results.append(r)
                }
                api.append(["role": "user", "content": results])
            } catch is CancellationError {
                return
            } catch {
                if !Task.isCancelled { setError(error.localizedDescription) }
                // the question goes out of the history, so it can be asked again
                if api.count > sendBase { api.removeSubrange(sendBase...) }
                return
            }
        }
    }

    private func setError(_ s: String) {
        guard !messages.isEmpty else { return }
        messages[messages.count - 1].error = s
    }

    private func appendText(_ s: String) {
        guard !messages.isEmpty else { return }
        let i = messages.count - 1
        if let j = messages[i].blocks.indices.last, messages[i].blocks[j].tool == nil {
            messages[i].blocks[j].text = (messages[i].blocks[j].text ?? "") + s
        } else {
            messages[i].blocks.append(ChatBlock(text: s))
        }
    }

    private func addTool(_ call: ChatToolCall) {
        guard !messages.isEmpty else { return }
        messages[messages.count - 1].blocks.append(ChatBlock(tool: call))
    }

    private func updateTool(_ id: String, _ f: (inout ChatToolCall) -> Void) {
        for i in messages.indices.reversed() {
            for j in messages[i].blocks.indices where messages[i].blocks[j].tool?.id == id {
                if var t = messages[i].blocks[j].tool {
                    f(&t)
                    messages[i].blocks[j].tool = t
                }
                return
            }
        }
    }

    // One request, streamed: the text appears while Claude writes it
    private func stream(key: String) async throws -> ([[String: Any]], String) {
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 300
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        let body: [String: Any] = ["model": model, "max_tokens": 8192, "stream": true,
                                   "system": systemPrompt, "messages": api,
                                   "tools": AgentTools.apiTools(access: mode == .agent ? AgentAccess.current : .read)]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (bytes, resp) = try await URLSession.shared.bytes(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status != 200 {
            var raw = ""
            for try await line in bytes.lines { raw += line }
            throw ChatError(status: status, body: raw)
        }
        var blocks: [Int: [String: Any]] = [:]
        var json: [Int: String] = [:]
        var stop = ""
        for try await line in bytes.lines {
            if Task.isCancelled { throw CancellationError() }
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard let d = payload.data(using: .utf8),
                  let ev = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { continue }
            switch ev["type"] as? String ?? "" {
            case "content_block_start":
                let i = ev["index"] as? Int ?? 0
                var b = ev["content_block"] as? [String: Any] ?? [:]
                if (b["type"] as? String) == "tool_use" {
                    b["input"] = [String: Any]()
                    json[i] = ""
                    let name = b["name"] as? String ?? ""
                    addTool(ChatToolCall(id: b["id"] as? String ?? "", name: name, title: AgentTools.title(name, [:])))
                }
                blocks[i] = b
            case "content_block_delta":
                let i = ev["index"] as? Int ?? 0
                let delta = ev["delta"] as? [String: Any] ?? [:]
                if let t = delta["text"] as? String {
                    // a copy first: reading and writing blocks[i] in one line isn't allowed
                    if var b = blocks[i] {
                        b["text"] = ((b["text"] as? String) ?? "") + t
                        blocks[i] = b
                    }
                    appendText(t)
                } else if let p = delta["partial_json"] as? String {
                    json[i, default: ""] += p
                }
            case "content_block_stop":
                let i = ev["index"] as? Int ?? 0
                if let s = json[i], var b = blocks[i] {
                    let input = (s.isEmpty ? nil : (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any]) ?? [:]
                    b["input"] = input
                    blocks[i] = b
                    let id = b["id"] as? String ?? ""
                    let name = b["name"] as? String ?? ""
                    updateTool(id) { $0.title = AgentTools.title(name, input) }
                }
            case "message_delta":
                if let d = ev["delta"] as? [String: Any], let s = d["stop_reason"] as? String { stop = s }
            case "error":
                let e = ev["error"] as? [String: Any] ?? [:]
                throw ChatError(status: 0, body: "", message: e["message"] as? String ?? "The answer stopped with an error.")
            default:
                break
            }
        }
        let content = blocks.keys.sorted().compactMap { i -> [String: Any]? in
            guard var b = blocks[i] else { return nil }
            if (b["type"] as? String) == "text", ((b["text"] as? String) ?? "").isEmpty { return nil }
            if (b["type"] as? String) == "text" { b = ["type": "text", "text": b["text"] ?? ""] }
            return b
        }
        return (content, stop)
    }

    // MARK: Tools

    private func runTool(id: String, name: String, input: [String: Any]) async -> (Any, Bool) {
        let r = await tools.call(name, input, access: mode == .agent ? AgentAccess.current : .read)
        updateTool(id) {
            $0.status = r.isError ? .failed : .done
            $0.detail = r.detail.isEmpty && r.isError ? r.text : r.detail
            $0.undo = r.undo
        }
        // the figures of run_python go back to Claude as images
        var content: [[String: Any]] = [["type": "text", "text": r.text]]
        for img in r.images.prefix(4) {
            content.append(["type": "image", "source": ["type": "base64", "media_type": AgentTools.mime(img), "data": img]])
        }
        return (content, r.isError)
    }

    func undo(_ call: ChatToolCall) {
        guard let u = call.undo else { return }
        tools.undo(u)
        updateTool(call.id) { $0.undo = u; $0.undone = true }
    }

    // the text of the code block at the cursor of the editor
    func insertAtCursor(_ code: String) {
        guard let tv = editor?.textView, let r = tv.selectedTextRange else { return }
        tv.replace(r, withText: code)
    }
}

struct ChatError: LocalizedError {
    let status: Int
    let body: String
    var message: String?

    var errorDescription: String? {
        if let m = message { return m }
        var m = ""
        if let d = body.data(using: .utf8), let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
           let e = o["error"] as? [String: Any] {
            m = e["message"] as? String ?? ""
        }
        switch status {
        case 401: return "The API key isn't valid. Check it in the settings of the chat."
        case 403: return "This key can't use the API" + (m.isEmpty ? "." : ": \(m)")
        case 429: return "Too many requests right now: wait a moment and try again."
        case 529, 503: return "Claude is overloaded right now: try again in a moment."
        default:
            if status == 400 && m.lowercased().contains("credit") { return "Your API account has no credit left: add some on console.anthropic.com." }
            return m.isEmpty ? "Error \(status) from the API." : m
        }
    }
}

// MARK: - The panel

struct ChatPanel: View {
    @ObservedObject var store: ChatStore
    let onClose: () -> Void
    @State private var input = ""
    @State private var showSettings = false
    @State private var keyField = ""
    @FocusState private var inputFocused: Bool
    @ObservedObject private var ws: Workspace

    init(store: ChatStore, ws: Workspace, onClose: @escaping () -> Void) {
        self.store = store
        self.onClose = onClose
        self.ws = ws
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            sourceTabs
            if store.source == .app {
                ConnectorView()
            } else if !store.hasKey || showSettings {
                settings
            } else {
                messageList
                inputBox
            }
        }
        .background(VS.sideBar)
    }

    private var header: some View {
        HStack(spacing: 4) {
            Text("CLAUDE").font(.system(size: 11, weight: .regular)).foregroundStyle(VS.fg).tracking(0.4)
            Spacer()
            if store.source == .api {
                ActionButton(icon: .newSession, help: "New Chat") { store.newChat() }
                ActionButton(icon: .settingsGear, help: "Chat Settings", active: showSettings) { showSettings.toggle() }
            }
            ActionButton(icon: .close, help: "Close", action: onClose)
        }
        .padding(.leading, 20).padding(.trailing, 8)
        .frame(height: VS.tabHeight)
    }

    // Claude app (connector, subscription) | API key (the chat here)
    private var sourceTabs: some View {
        HStack(spacing: 18) {
            sourceTab("Claude app", .app)
            sourceTab("API key", .api)
            Spacer()
        }
        .padding(.horizontal, 20)
        .frame(height: 30)
        .overlay(alignment: .bottom) { Rectangle().fill(VS.border).frame(height: 1) }
    }

    private func sourceTab(_ title: String, _ s: ChatStore.Source) -> some View {
        let on = store.source == s
        return Button {
            store.source = s
            showSettings = false
        } label: {
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                Text(title)
                    .font(.system(size: 12, weight: on ? .semibold : .regular))
                    .foregroundStyle(on ? VS.fg : VS.descFg)
                Spacer(minLength: 0)
                Rectangle().fill(on ? ClaudeMark.orange : Color.clear).frame(height: 2)
            }
            .fixedSize(horizontal: true, vertical: false)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Settings: the key, the model

    private var settings: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        ClaudeMark(size: 22)
                        Text("Claude").font(.system(size: 20, weight: .semibold)).foregroundStyle(VS.fg)
                    }
                    Text("Ask questions about your code, get errors explained, or let Claude change your files and run them to check its work.")
                        .font(.system(size: 13)).foregroundStyle(VS.descFg).fixedSize(horizontal: false, vertical: true)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("API KEY").font(.system(size: 11, weight: .semibold)).foregroundStyle(VS.descFg)
                    SecureField("", text: $keyField, prompt: Text(store.hasKey ? "•••••••• (saved)" : "sk-ant-…").foregroundStyle(Color(hex: 0x989898)))
                        .font(.system(size: 13, design: .monospaced)).foregroundStyle(VS.fg)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(.horizontal, 8).frame(height: 28)
                        .background(VS.input)
                        .overlay(RoundedRectangle(cornerRadius: 2).stroke(VS.inputBorder, lineWidth: 1))
                    HStack(spacing: 8) {
                        VSButton(title: "Save Key", enabled: !keyField.trimmingCharacters(in: .whitespaces).isEmpty) {
                            store.setKey(keyField)
                            keyField = ""
                            showSettings = false
                        }
                        if store.hasKey {
                            VSButton(title: "Remove Key", secondary: true) { store.setKey("") }
                        }
                    }
                    Text("Create a key on console.anthropic.com (Settings › API Keys). The API is paid by use, separately from a Claude subscription. The key stays in the Keychain of this iPad.")
                        .font(.system(size: 11)).foregroundStyle(VS.descFg).fixedSize(horizontal: false, vertical: true)
                    Link("Open console.anthropic.com", destination: URL(string: "https://console.anthropic.com/settings/keys")!)
                        .font(.system(size: 12)).foregroundStyle(VS.accent)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("MODEL").font(.system(size: 11, weight: .semibold)).foregroundStyle(VS.descFg)
                    ForEach(ChatModel.all) { m in
                        choiceRow(m.name, m.detail, store.model == m.id) { store.model = m.id }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("MODE").font(.system(size: 11, weight: .semibold)).foregroundStyle(VS.descFg)
                    ForEach(ChatMode.allCases) { m in
                        choiceRow(m.rawValue, m.detail, store.mode == m) { store.mode = m }
                    }
                }
                if store.mode == .agent {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("WHAT CLAUDE CAN DO (AGENT MODE)").font(.system(size: 11, weight: .semibold)).foregroundStyle(VS.descFg)
                        AgentAccessPicker()
                    }
                }
                if store.hasKey {
                    VSButton(title: "Done", secondary: true) { showSettings = false }
                }
            }
            .padding(16)
        }
    }

    private func choiceRow(_ title: String, _ detail: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: on ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 14)).foregroundStyle(on ? VS.accent : VS.descFg)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13)).foregroundStyle(VS.fg)
                    Text(detail).font(.system(size: 11)).foregroundStyle(VS.descFg)
                }
                Spacer()
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Messages

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if store.messages.isEmpty { welcome }
                    ForEach(store.messages) { m in
                        messageView(m).id(m.id)
                    }
                    Color.clear.frame(height: 4).id("bottom")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: store.messages) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 10) {
            ClaudeMark(size: 30)
            Text("Ask Claude").font(.system(size: 18, weight: .semibold)).foregroundStyle(VS.fg)
            Text(store.mode == .agent ? "Agent mode: Claude can edit your files and run them." : "Ask mode: Claude reads your files and answers.")
                .font(.system(size: 12)).foregroundStyle(VS.descFg)
            VStack(alignment: .leading, spacing: 6) {
                suggestion("Explain this file")
                suggestion("Why does my code give this error?")
                suggestion("Add comments to the code")
                suggestion("Write tests for the functions of this file")
            }
            .padding(.top, 4)
        }
        .padding(.top, 20)
    }

    private func suggestion(_ s: String) -> some View {
        Button { store.send(s) } label: {
            Text(s).font(.system(size: 12)).foregroundStyle(VS.fg)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func messageView(_ m: ChatMessage) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if m.role == .user {
                    ProfileAvatar(profile: AccountStore.shared.active, photo: AccountStore.shared.activePhoto, size: 20)
                    Text(AccountStore.shared.active.displayName == "Default" ? "You" : AccountStore.shared.active.displayName)
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(VS.fg)
                } else {
                    ClaudeMark(size: 15)
                        .frame(width: 20, height: 20)
                    Text("Claude").font(.system(size: 12, weight: .semibold)).foregroundStyle(VS.fg)
                }
                if let c = m.context {
                    HStack(spacing: 3) {
                        FileIcon(path: c, size: 12)
                        Text(c).font(.system(size: 11)).foregroundStyle(VS.descFg)
                    }
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 4))
                }
            }
            ForEach(m.blocks) { b in
                if let t = b.text {
                    ChatMarkdown(text: t, onInsert: { store.insertAtCursor($0) })
                } else if let call = b.tool {
                    toolRow(call)
                }
            }
            if m.role == .assistant && m.blocks.isEmpty && m.error == nil && store.busy && m.id == store.messages.last?.id {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Thinking…").font(.system(size: 12)).foregroundStyle(VS.descFg)
                }
            }
            if let e = m.error {
                HStack(alignment: .top, spacing: 6) {
                    Codicon(.error, size: 14, color: Color(hex: 0xF14C4C))
                    Text(e).font(.system(size: 12)).foregroundStyle(Color(hex: 0xF48771)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func toolRow(_ c: ChatToolCall) -> some View {
        HStack(spacing: 6) {
            switch c.status {
            case .running: ProgressView().controlSize(.mini).frame(width: 14, height: 14)
            case .done: Codicon(.check, size: 13, color: Color(hex: 0x89D185))
            case .failed: Codicon(.close, size: 13, color: Color(hex: 0xF14C4C))
            }
            Text(c.title).font(.system(size: 12)).foregroundStyle(VS.fg).lineLimit(1)
            if !c.detail.isEmpty {
                Text(c.detail).font(.system(size: 11)).foregroundStyle(VS.descFg).lineLimit(1)
            }
            Spacer(minLength: 4)
            if c.undo != nil {
                if c.undone {
                    Text("Undone").font(.system(size: 11)).foregroundStyle(VS.descFg)
                } else {
                    Button("Undo") { store.undo(c) }
                        .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(VS.accent)
                }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(VS.border, lineWidth: 1))
    }

    // MARK: The box to write in

    private var inputBox: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let a = store.attachment { attachmentChip(a) }
            if let n = ws.activeName {
                Button { store.includeFile.toggle() } label: {
                    HStack(spacing: 4) {
                        FileIcon(path: n, size: 12)
                        Text(Workspace.displayName(n)).font(.system(size: 11))
                            .foregroundStyle(store.includeFile ? VS.fg : VS.descFg)
                            .strikethrough(!store.includeFile)
                        Text(store.includeFile ? "Current file" : "Not attached").font(.system(size: 10)).foregroundStyle(VS.descFg)
                    }
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(.plain)
                .help("Attach the open file to your question")
            }
            QuickPromptList(text: input) { p in
                input = ""
                store.send(p.prompt)
            }
            TextField("", text: $input, prompt: Text(store.mode == .agent ? "Ask Claude to change your code… (/ for quick prompts)" : "Ask Claude… (/ for quick prompts)")
                .foregroundStyle(Color(hex: 0x989898)), axis: .vertical)
                .font(.system(size: 13)).foregroundStyle(VS.fg)
                .lineLimit(1...10)
                .focused($inputFocused)
                .onKeyPress(.return, phases: .down) { press in
                    if press.modifiers.contains(.shift) { return .ignored }
                    submit()
                    return .handled
                }
            HStack(spacing: 6) {
                Menu {
                    ForEach(ChatMode.allCases) { m in
                        Button { store.mode = m } label: { Text(m.rawValue + (store.mode == m ? "  ✓" : "")) }
                    }
                } label: {
                    Text(store.mode.rawValue).font(.system(size: 11)).foregroundStyle(VS.fg)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
                }
                Menu {
                    ForEach(ChatModel.all) { m in
                        Button { store.model = m.id } label: { Text(m.name + (store.model == m.id ? "  ✓" : "")) }
                    }
                } label: {
                    Text(store.modelName).font(.system(size: 11)).foregroundStyle(VS.descFg).lineLimit(1)
                }
                Spacer()
                if store.busy {
                    ActionButton(icon: .stopCircle, help: "Stop") { store.stop() }
                } else {
                    ActionButton(icon: .send, help: "Send (⏎)", color: input.trimmingCharacters(in: .whitespaces).isEmpty ? VS.descFg : VS.accent) {
                        submit()
                    }
                }
            }
        }
        .padding(8)
        .background(VS.input, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(inputFocused ? VS.accent : VS.inputBorder, lineWidth: 1))
        .padding(10)
    }

    private func attachmentChip(_ a: ChatAttachment) -> some View {
        HStack(spacing: 4) {
            Codicon(.globe, size: 12, color: VS.descFg)
            Text(a.label).font(.system(size: 11)).foregroundStyle(VS.fg)
            Button { store.attachment = nil } label: { Codicon(.close, size: 11, color: VS.descFg) }.buttonStyle(.plain)
        }
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 4))
    }

    private func submit() {
        let t = input
        guard !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !store.busy else { return }
        input = ""
        store.send(QuickPrompt.expand(t))
    }
}

// MARK: - The text of an answer: Markdown, and code blocks with Copy / Insert at Cursor

struct ChatMarkdown: View {
    let text: String
    let onInsert: (String) -> Void

    enum Part { case text(String), code(String, String) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(ChatMarkdown.parts(text).enumerated()), id: \.offset) { _, p in
                switch p {
                case .text(let t):
                    MarkdownBlock(text: t)
                        .textSelection(.enabled)
                case .code(let lang, let code):
                    codeBlock(lang, code)
                }
            }
        }
    }

    private func codeBlock(_ lang: String, _ code: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 2) {
                Text(lang.isEmpty ? "code" : lang).font(.system(size: 10)).foregroundStyle(VS.descFg)
                Spacer()
                ActionButton(icon: .copy, help: "Copy", size: 22, iconSize: 13) { UIPasteboard.general.string = code }
                ActionButton(icon: .insert, help: "Insert at Cursor", size: 22, iconSize: 13) { onInsert(code) }
            }
            .padding(.leading, 8).padding(.trailing, 2)
            .frame(height: 24)
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(size: 12, design: .monospaced)).foregroundStyle(VS.fg)
                    .textSelection(.enabled)
                    .padding(.horizontal, 8).padding(.bottom, 8)
            }
        }
        .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(VS.border, lineWidth: 1))
    }

    static func parts(_ s: String) -> [Part] {
        var out: [Part] = []
        var buf: [String] = []
        var code: [String]?
        var lang = ""
        for line in s.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("```") {
                if let c = code {
                    out.append(.code(lang, c.joined(separator: "\n")))
                    code = nil
                } else {
                    if !buf.isEmpty { out.append(.text(buf.joined(separator: "\n"))); buf = [] }
                    lang = String(t.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                    code = []
                }
                continue
            }
            if code != nil { code?.append(line) } else { buf.append(line) }
        }
        if let c = code { out.append(.code(lang, c.joined(separator: "\n"))) }   // still being written
        if !buf.isEmpty { out.append(.text(buf.joined(separator: "\n"))) }
        return out
    }
}

// An observer of NotificationCenter that removes itself once
final class ObserverBox {
    var token: NSObjectProtocol?
    func remove() {
        if let t = token { NotificationCenter.default.removeObserver(t) }
        token = nil
    }
}

struct ChatAttachment {
    let label: String
    let text: String
}
