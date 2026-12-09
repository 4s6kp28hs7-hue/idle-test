import SwiftUI
import UIKit
import Security

// MARK: - The Claude app connector: Idle keeps a WebSocket open with your bridge (a Cloudflare Worker),
// and the Claude app — added as a custom connector with the address shown here — calls Idle through it.
// Claude asks "read main.py" → the bridge → this client runs the tool (AgentTools) → the answer goes back.

struct BridgeEvent: Identifiable {
    let id = UUID()
    let date = Date()
    let name: String
    let title: String
    var detail: String
    var failed: Bool
    var undo: ChatUndo?
    var undone = false
}

@MainActor
final class BridgeClient: ObservableObject {
    static let shared = BridgeClient()

    enum Status: Equatable { case off, connecting, connected, failed }

    @Published private(set) var status: Status = .off
    @Published private(set) var message = ""
    @Published private(set) var events: [BridgeEvent] = []
    @Published private(set) var busy = false               // Claude is running a tool right now
    @Published private(set) var secret: String
    @Published var enabled: Bool {
        didSet {
            UserDefaults.standard.set(enabled, forKey: "bridge.enabled")
            if enabled { connect() } else { disconnect() }
        }
    }
    @Published var server: String {
        didSet { UserDefaults.standard.set(server, forKey: "bridge.server") }
    }
    // how much Claude can do (shared with the Chat in Agent mode)
    @Published var access: AgentAccess {
        didSet { AgentAccess.current = access }
    }

    weak var tools: AgentTools?
    private var task: URLSessionWebSocketTask?
    private let session = URLSession(configuration: .default)
    private var pingTimer: Timer?
    private var retry = 0
    private var generation = 0
    private static let secretAccount = "bridge.secret"

    private init() {
        LaunchGuard.mark("Claude connector")
        let d = UserDefaults.standard
        enabled = d.bool(forKey: "bridge.enabled")
        server = d.string(forKey: "bridge.server") ?? ""
        access = AgentAccess.current
        if let s = Keychain.read(BridgeClient.secretAccount), s.count >= 24 {
            secret = s
        } else {
            let s = BridgeClient.newSecret()
            Keychain.write(s, BridgeClient.secretAccount)
            secret = s
        }
    }

    static let instructions = """
    These tools work inside Idle Pro, a code editor for iPad that looks and works like VS Code.
    Python runs in Pyodide (CPython in WebAssembly): input() works, the files of the open folder can be read and written,
    numpy/pandas/matplotlib are available, pure-Python packages can be installed (await micropip.install in run_python,
    or pip install with terminal_run). No subprocesses, no raw sockets. It also runs .js files (like node), .sql files (SQLite)
    and Jupyter notebooks (notebook_read, notebook_edit, notebook_run), and has an integrated browser (browser_ tools).
    Start with get_state (what the user sees) or get_open_file. app_screenshot shows the whole interface.
    Prefer edit_file for small changes, then run the code (run_file, run_python, terminal_run) to check it works.
    With full access you can run any command of the app (list_commands, run_command), change settings
    (get_settings, update_settings), type in the terminal and use the debugger (debug).
    Every part of the app has its tool: layout (views, panels, editor groups, tabs), editor (select, undo, comment…),
    theme (create color themes), focus, profiles, notifications, extensions (install, settings, write new ones), pet,
    git (commit with a message, branches, push…), python_env, keybindings, browser_manage, local_history, visualize,
    pdf, live_preview, live_share, remote. Ask the user before deleting folders, discarding changes or publishing.
    The user sees every change live in the editor (the changed lines are marked in orange) and can undo it.
    If a tool is not allowed, the user chose a lower access level in Idle Pro: tell them what you need.
    The user is often a student: explain clearly, in the user's language.
    """

    // 32 random bytes, in letters and digits (URL-safe)
    static func newSecret() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    // "https://idle-bridge.me.workers.dev/" → "idle-bridge.me.workers.dev"
    var host: String {
        var h = server.trimmingCharacters(in: .whitespacesAndNewlines)
        for p in ["https://", "http://", "wss://", "ws://"] where h.lowercased().hasPrefix(p) { h = String(h.dropFirst(p.count)) }
        if let slash = h.firstIndex(of: "/") { h = String(h[..<slash]) }
        return h
    }

    var connectorURL: String { host.isEmpty ? "" : "https://\(host)/mcp/\(secret)" }

    // MARK: Connecting

    // the window whose folder Claude works in (the last one opened)
    func attach(_ t: AgentTools) {
        tools = t
        if enabled && status != .connected && status != .connecting { connect() }
    }

    func connect() {
        guard enabled else { return }
        guard !host.isEmpty, let url = URL(string: "wss://\(host)/app/\(secret)") else {
            status = .failed
            message = "Write the address of your bridge first."
            return
        }
        close()
        generation += 1
        let gen = generation
        status = .connecting
        message = "Connecting to \(host)…"
        let t = session.webSocketTask(with: url)
        task = t
        t.resume()
        receive(t, gen)
        let folder = tools?.ws?.folderTitle ?? ""
        // the tools and how to use them: the bridge gives them to Claude (new tools need no new bridge)
        send(["type": "hello", "folder": folder, "app": "Idle Pro",
              "tools": AgentTools.mcpTools(), "instructions": BridgeClient.instructions])
        // a ping every 25 seconds keeps the connection open (the bridge answers "pong" by itself)
        let timer = Timer(timeInterval: 25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.ping(gen) }
        }
        RunLoop.main.add(timer, forMode: .common)
        pingTimer = timer
    }

    func disconnect() {
        close()
        generation += 1
        status = .off
        message = ""
    }

    private func close() {
        pingTimer?.invalidate()
        pingTimer = nil
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
    }

    // back in the app: iOS closes the connection in the background, so it opens again
    func wake() {
        if enabled && status != .connected { retry = 0; connect() }
    }

    func resetSecret() {
        let s = BridgeClient.newSecret()
        Keychain.write(s, BridgeClient.secretAccount)
        secret = s
        if enabled { connect() }
    }

    private func ping(_ gen: Int) {
        guard gen == generation, let t = task else { return }
        t.send(.string("ping")) { _ in }
    }

    private func send(_ obj: [String: Any]) {
        guard let t = task, let d = try? JSONSerialization.data(withJSONObject: obj),
              let s = String(data: d, encoding: .utf8) else { return }
        t.send(.string(s)) { _ in }
    }

    private func receive(_ t: URLSessionWebSocketTask, _ gen: Int) {
        t.receive { [weak self] result in
            Task { @MainActor in self?.received(result, t, gen) }
        }
    }

    private func received(_ result: Result<URLSessionWebSocketTask.Message, Error>, _ t: URLSessionWebSocketTask, _ gen: Int) {
        guard gen == generation else { return }
        switch result {
        case .failure(let e):
            status = .failed
            message = BridgeClient.describe(e, t)
            scheduleReconnect(gen)
        case .success(let m):
            if case .string(let s) = m { handle(s) }
            receive(t, gen)
        }
    }

    static func describe(_ e: Error, _ t: URLSessionWebSocketTask) -> String {
        if let r = t.response as? HTTPURLResponse {
            if r.statusCode == 404 { return "The bridge answered 404: check the address." }
            return "The bridge answered \(r.statusCode)."
        }
        let ns = e as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCannotFindHost { return "Can't find this address: check it." }
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorNotConnectedToInternet { return "No internet connection." }
        return "Disconnected: \(e.localizedDescription)"
    }

    private func scheduleReconnect(_ gen: Int) {
        guard enabled else { return }
        let delay = min(30.0, pow(2.0, Double(retry)))
        retry += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            MainActor.assumeIsolated {
                guard let self = self, self.enabled, gen == self.generation, self.status != .connected else { return }
                self.connect()
            }
        }
    }

    private func handle(_ s: String) {
        if s == "pong" {
            if status != .connected { status = .connected; message = "" }
            return
        }
        guard let d = s.data(using: .utf8), let m = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return }
        switch m["type"] as? String {
        case "welcome":
            status = .connected
            message = ""
            retry = 0
        case "call":
            let id = m["id"] as? String ?? ""
            let name = m["name"] as? String ?? ""
            let args = m["args"] as? [String: Any] ?? [:]
            Task { await self.run(id, name, args) }
        default:
            break
        }
    }

    // A tool asked by Claude: it runs in the folder of the window, and the answer goes back
    private func run(_ id: String, _ name: String, _ args: [String: Any]) async {
        guard let tools = tools else {
            send(["type": "result", "id": id, "isError": true, "text": "No folder is open in Idle Pro."])
            return
        }
        busy = true
        Perf.phase = "Claude app: " + name
        let t0 = CFAbsoluteTimeGetCurrent()
        let r = await tools.call(name, args, access: AgentAccess.current)
        let ms = Int((CFAbsoluteTimeGetCurrent() - t0) * 1000)
        if ms > 1500 { Perf.note("Claude app tool \(name) took \(ms) ms") }
        busy = false
        var reply: [String: Any] = ["type": "result", "id": id, "text": r.text, "isError": r.isError]
        if !r.images.isEmpty { reply["images"] = Array(r.images.prefix(4)) }
        send(reply)
        if !AgentAccess.current.allows(name) {
            AppNotifications.shared.post("Claude wanted to use \(name), which needs \"\(AgentAccess.level(of: name).title)\": change it in Claude › access")
        }
        let ev = BridgeEvent(name: name, title: AgentTools.title(name, args),
                             detail: r.isError ? r.text : r.detail, failed: r.isError, undo: r.undo)
        events.insert(ev, at: 0)
        if events.count > 60 { events.removeLast(events.count - 60) }
    }

    func undo(_ ev: BridgeEvent) {
        guard let u = ev.undo, let i = events.firstIndex(where: { $0.id == ev.id }) else { return }
        tools?.undo(u)
        events[i].undone = true
    }

    func clearEvents() { events = [] }
}

// MARK: - The page of the connector (in the Chat panel)

struct ConnectorView: View {
    @ObservedObject var bridge = BridgeClient.shared
    @ObservedObject private var activity = ClaudeActivity.shared
    @State private var showHelp = false
    @State private var copied = false
    @State private var confirmReset = false
    @State private var showConnection = false

    private var connected: Bool { bridge.enabled && bridge.status == .connected }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if connected {
                    connectedPage
                } else {
                    setupPage
                }
            }
            .padding(16)
        }
        .confirmationDialog("Make a new secret address?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("New Address", role: .destructive) { bridge.resetSecret() }
        } message: {
            Text("The connector you added to Claude stops working: you'll have to add it again with the new address.")
        }
    }

    // MARK: Connected: what Claude is doing, what it may do, what it did

    @ViewBuilder private var connectedPage: some View {
        HStack(alignment: .top, spacing: 10) {
            ClaudeMark(size: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text("Claude app").font(.system(size: 16, weight: .semibold)).foregroundStyle(VS.fg)
                HStack(spacing: 6) {
                    Circle().fill(Color(hex: 0x89D185)).frame(width: 7, height: 7)
                    Text("Connected · " + (bridge.tools?.ws?.folderTitle ?? "this folder"))
                        .font(.system(size: 12)).foregroundStyle(VS.fg)
                }
            }
            Spacer()
        }
        Text("Talk to Claude in its app, with your subscription: it works here, in this folder. You see every change live, with Undo.")
            .font(.system(size: 12)).foregroundStyle(VS.descFg).fixedSize(horizontal: false, vertical: true)
        nowRow
        VStack(alignment: .leading, spacing: 6) {
            Text("WHAT CLAUDE CAN DO").font(.system(size: 11, weight: .semibold)).foregroundStyle(VS.descFg)
            AgentAccessPicker()
        }
        activityList
        connectionSection
    }

    // what Claude is doing right now
    private var nowRow: some View {
        HStack(spacing: 8) {
            if activity.busy {
                ProgressView().controlSize(.small).tint(ClaudeMark.orange)
            } else {
                Image(systemName: activity.doing == nil ? "ellipsis.bubble" : "checkmark")
                    .font(.system(size: 12)).foregroundStyle(activity.doing == nil ? VS.descFg : ClaudeMark.orange)
            }
            Text(activity.doing ?? "Waiting for Claude: ask it something in the Claude app")
                .font(.system(size: 12)).foregroundStyle(activity.doing == nil ? VS.descFg : VS.fg)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ClaudeMark.orange.opacity(activity.doing == nil ? 0.04 : 0.12), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(ClaudeMark.orange.opacity(activity.doing == nil ? 0.15 : 0.45), lineWidth: 1))
    }

    // the address, the bridge, off and on: folded away once it works
    private var connectionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(.easeOut(duration: 0.15)) { showConnection.toggle() } } label: {
                HStack(spacing: 6) {
                    Image(systemName: showConnection ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                    Text("CONNECTION").font(.system(size: 11, weight: .semibold))
                    Spacer()
                }
                .foregroundStyle(VS.descFg)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if showConnection {
                Toggle(isOn: $bridge.enabled) {
                    Text("Connected to the Claude app").font(.system(size: 13)).foregroundStyle(VS.fg)
                }
                .tint(ClaudeMark.orange)
                serverField
                addressRow
                Button("New Secret Address…") { confirmReset = true }
                    .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(VS.descFg)
            }
        }
    }

    // MARK: Not connected yet: the three steps

    @ViewBuilder private var setupPage: some View {
        header
        Toggle(isOn: $bridge.enabled) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Connect to the Claude app").font(.system(size: 13)).foregroundStyle(VS.fg)
                Text("Works while Idle Pro is open").font(.system(size: 11)).foregroundStyle(VS.descFg)
            }
        }
        .tint(ClaudeMark.orange)
        step(1, "Your bridge") {
            serverField
            Button(showHelp ? "Hide the steps" : "How to create it (once, free)") { showHelp.toggle() }
                .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(VS.accent)
            if showHelp { help }
        }
        step(2, "Add it to Claude") {
            Text("In Claude: Settings › Connectors › Add custom connector. Name: Idle Pro. URL: this address.")
                .font(.system(size: 12)).foregroundStyle(VS.descFg).fixedSize(horizontal: false, vertical: true)
            addressRow
        }
        step(3, "Ask Claude") {
            Text("In a chat, turn on the Idle Pro connector and ask, for example: \"look at the file I have open and fix the error\". You see every change live here, and you can undo it.")
                .font(.system(size: 12)).foregroundStyle(VS.descFg).fixedSize(horizontal: false, vertical: true)
        }
        VStack(alignment: .leading, spacing: 6) {
            Text("WHAT CLAUDE CAN DO").font(.system(size: 11, weight: .semibold)).foregroundStyle(VS.descFg)
            AgentAccessPicker()
        }
        activityList
        Button("New Secret Address…") { confirmReset = true }
            .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(VS.descFg)
    }

    private var serverField: some View {
        TextField("", text: $bridge.server, prompt: Text("idle-bridge.yourname.workers.dev").foregroundStyle(Color(hex: 0x989898)))
            .font(.system(size: 13, design: .monospaced)).foregroundStyle(VS.fg)
            .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
            .onSubmit { if bridge.enabled { bridge.connect() } }
            .padding(.horizontal, 8).frame(height: 28)
            .background(VS.input)
            .overlay(RoundedRectangle(cornerRadius: 2).stroke(VS.inputBorder, lineWidth: 1))
    }

    @ViewBuilder private var addressRow: some View {
        if bridge.connectorURL.isEmpty {
            Text("The address appears here once the bridge is written above.").font(.system(size: 12)).italic().foregroundStyle(VS.descFg)
        } else {
            HStack(spacing: 6) {
                Text(bridge.connectorURL)
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(VS.fg)
                    .lineLimit(1).truncationMode(.middle)
                    .padding(.horizontal, 8).frame(height: 26)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 4))
                VSButton(title: copied ? "Copied" : "Copy") {
                    UIPasteboard.general.string = bridge.connectorURL
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                }
            }
            Text("Keep this address private: it's the key to your folder.")
                .font(.system(size: 11)).foregroundStyle(Color(hex: 0xCCA700))
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ClaudeMark(size: 22)
                Text("Claude app").font(.system(size: 18, weight: .semibold)).foregroundStyle(VS.fg)
            }
            Text("Talk to Claude in its app — with your subscription — and let it work in this folder: read your files, change them, run them and use the app.")
                .font(.system(size: 12)).foregroundStyle(VS.descFg).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Circle().fill(statusColor).frame(width: 8, height: 8)
                Text(statusText).font(.system(size: 12)).foregroundStyle(VS.fg)
                if bridge.busy { ProgressView().controlSize(.mini) }
            }
            if !bridge.message.isEmpty && bridge.status != .connected {
                Text(bridge.message).font(.system(size: 11)).foregroundStyle(VS.descFg).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var statusColor: Color {
        switch bridge.status {
        case .off: return Color(hex: 0x6D6D6D)
        case .connecting: return Color(hex: 0xCCA700)
        case .connected: return Color(hex: 0x89D185)
        case .failed: return Color(hex: 0xF14C4C)
        }
    }

    private var statusText: String {
        switch bridge.status {
        case .off: return "Off"
        case .connecting: return "Connecting…"
        case .connected: return "Connected: Claude can reach this folder"
        case .failed: return "Not connected (trying again)"
        }
    }

    private func step<Content: View>(_ n: Int, _ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("\(n)").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.white)
                    .frame(width: 18, height: 18).background(ClaudeMark.orange, in: Circle())
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(VS.fg)
            }
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(VS.border, lineWidth: 1))
    }

    private var help: some View {
        VStack(alignment: .leading, spacing: 6) {
            helpLine("1", "The bridge is the idle-bridge folder of your idle-pro repository on GitHub.")
            helpLine("2", "On dash.cloudflare.com (free account): Workers & Pages › Create › Import a repository, pick idle-pro, set Root directory to idle-bridge and Deploy.")
            helpLine("3", "Copy the address it gets (…workers.dev) and paste it above.")
        }
        .padding(.top, 2)
    }

    private func helpLine(_ n: String, _ t: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text(n + ".").font(.system(size: 12, weight: .semibold)).foregroundStyle(VS.descFg)
            Text(t).font(.system(size: 12)).foregroundStyle(VS.descFg).fixedSize(horizontal: false, vertical: true)
        }
    }

    // what Claude did (with Undo for the changes)
    @ViewBuilder private var activityList: some View {
        if !bridge.events.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("WHAT CLAUDE DID").font(.system(size: 11, weight: .semibold)).foregroundStyle(VS.descFg)
                    Spacer()
                    Button("Clear") { bridge.clearEvents() }
                        .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(VS.descFg)
                }
                ForEach(bridge.events) { ev in
                    HStack(spacing: 6) {
                        Codicon(ev.failed ? .close : .check, size: 13, color: ev.failed ? Color(hex: 0xF14C4C) : Color(hex: 0x89D185))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(ev.title).font(.system(size: 12)).foregroundStyle(VS.fg).lineLimit(1)
                            if !ev.detail.isEmpty {
                                Text(ev.detail).font(.system(size: 11)).foregroundStyle(VS.descFg).lineLimit(2)
                            }
                        }
                        Spacer(minLength: 4)
                        Text(ev.date, style: .time).font(.system(size: 10)).foregroundStyle(VS.descFg)
                        if ev.undo != nil {
                            if ev.undone {
                                Text("Undone").font(.system(size: 11)).foregroundStyle(VS.descFg)
                            } else {
                                Button("Undo") { bridge.undo(ev) }
                                    .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(VS.accent)
                            }
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 5))
                }
            }
        }
    }
}

// The item of the status bar (only when the connector is on); it watches the connector by itself,
// so the whole window isn't redrawn when the connector changes
struct BridgeStatusItem: View {
    let fg: Color
    let action: () -> Void
    @ObservedObject private var bridge = BridgeClient.shared
    @ObservedObject private var activity = ClaudeActivity.shared

    var body: some View {
        // shown with the connector on, and while Claude works from the Chat too
        if bridge.enabled || activity.doing != nil {
            StatusItem(fg: fg, help: bridge.status == .connected ? "Claude app connected" : "Claude") {
                ClaudeMark(size: 12)
                    .opacity(bridge.status == .connected || activity.doing != nil ? 1 : 0.45)
                if let d = activity.doing {
                    Text(activity.busy ? d + "…" : d)
                } else if bridge.busy {
                    Text("Working…")
                } else if bridge.enabled && bridge.status != .connected {
                    Text(bridge.status == .connecting ? "Connecting…" : "Offline")
                }
            } action: { action() }
        }
    }
}


// MARK: - The access of Claude (Claude app and Chat in Agent mode)
struct AgentAccessPicker: View {
    @State private var level = AgentAccess.current

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(AgentAccess.allCases) { a in
                Button {
                    level = a
                    BridgeClient.shared.access = a
                } label: {
                    HStack(alignment: .top, spacing: 9) {
                        Image(systemName: level == a ? "largecircle.fill.circle" : "circle")
                            .font(.system(size: 14))
                            .foregroundStyle(level == a ? ClaudeMark.orange : VS.descFg)
                            .padding(.top, 1)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(a.title).font(.system(size: 13)).foregroundStyle(VS.fg)
                            Text(a.detail).font(.system(size: 11)).foregroundStyle(VS.descFg)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}
