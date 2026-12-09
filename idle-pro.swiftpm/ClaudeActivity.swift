import SwiftUI

// MARK: - Where Claude is working (chat with the API key or the Claude app connector):
// what it is doing now, and the file and lines of its last change. The editor tints those lines
// in orange with Claude's name on the first one, the status bar says what it is doing, and with
// "Follow" on the editor opens the file Claude is changing, at the line.

@MainActor
final class ClaudeActivity: ObservableObject {
    static let shared = ClaudeActivity()
    static let color: UInt32 = 0xD87857

    @Published private(set) var doing: String?               // "Editing main.py"
    @Published private(set) var busy = false
    // Claude is at work (a tool, or the Chat writing): stays on a moment between tools, so the
    // status bar doesn't flicker
    @Published private(set) var working = false
    private var workingOff: DispatchWorkItem?
    private var thinking = false

    private func setWorking(_ on: Bool) {
        workingOff?.cancel()
        if on {
            if !working { working = true }
            return
        }
        let w = DispatchWorkItem { [weak self] in
            guard let self = self, !self.busy, !self.thinking else { return }
            self.working = false
        }
        workingOff = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: w)
    }

    // the Chat (API key) is writing an answer
    func setThinking(_ on: Bool) {
        thinking = on
        setWorking(on || busy)
    }
    @Published private(set) var file: String?                // the file of the last change
    @Published private(set) var lines: ClosedRange<Int>?     // its changed lines (from 1)
    @Published var follow: Bool {
        didSet { UserDefaults.standard.set(follow, forKey: "claude.follow") }
    }
    private var clearing: DispatchWorkItem?

    private init() {
        follow = UserDefaults.standard.object(forKey: "claude.follow") as? Bool ?? true
    }

    // a tool starts
    func begin(_ text: String) {
        clearing?.cancel()
        doing = text
        busy = true
        setWorking(true)
    }

    // a file was changed: these lines
    func changed(_ path: String, _ r: ClosedRange<Int>?) {
        file = path
        lines = r
    }

    // the tool is done: the marks stay a few seconds, then go away
    func end() {
        busy = false
        setWorking(thinking)
        let w = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.doing = nil
            self.file = nil
            self.lines = nil
        }
        clearing = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: w)
    }

    // the notes of the editor for a file
    func notes(for name: String) -> [Int: InlineNote] {
        guard file == name, let r = lines else { return [:] }
        var out: [Int: InlineNote] = [:]
        let label = busy ? "Claude is editing" : "Claude"
        for n in r.prefix(400) {
            out[n] = InlineNote(text: n == r.lowerBound ? label : "", color: ClaudeActivity.color,
                                icon: n == r.lowerBound ? "ClaudeLogo" : nil)
        }
        return out
    }

    // The lines that differ between two texts (in the new text)
    static func changedLines(_ a: String, _ b: String) -> ClosedRange<Int>? {
        let x = a.components(separatedBy: "\n")
        let y = b.components(separatedBy: "\n")
        var i = 0
        while i < x.count && i < y.count && x[i] == y[i] { i += 1 }
        if i == x.count && i == y.count { return nil }
        var j = 0
        while j < x.count - i && j < y.count - i && x[x.count - 1 - j] == y[y.count - 1 - j] { j += 1 }
        let lastIndex = min(max(i, y.count - 1 - j), max(0, y.count - 1))
        let first = min(i, max(0, y.count - 1))
        return (first + 1)...(lastIndex + 1)
    }

    // what a tool does, in a few words (the status bar)
    static func describe(_ name: String, _ path: String) -> String {
        let f = path.isEmpty ? "" : Workspace.displayName(path)
        switch name {
        case "list_files": return "Looking at the files"
        case "read_file": return "Reading " + f
        case "get_open_file": return "Looking at the editor"
        case "get_problems": return "Reading the problems"
        case "get_terminal": return "Reading the terminal"
        case "open_file": return "Opening " + f
        case "write_file": return "Writing " + f
        case "edit_file": return "Editing " + f
        case "delete_file": return "Deleting " + f
        case "run_file": return "Running " + f
        case "run_python": return "Running Python"
        case "browser_open": return "Opening a page"
        case "browser_read": return "Reading the page"
        case "browser_screenshot": return "Looking at the page"
        case "browser_run_js": return "Working in the page"
        default: return "Working"
        }
    }
}


// The edge of the screen under the status bar: Claude's color while Claude works (fading in and out)
struct ClaudeEdge: View {
    let base: Color
    @ObservedObject private var activity = ClaudeActivity.shared

    var body: some View {
        ZStack {
            base
            Color(hex: ClaudeActivity.color).opacity(activity.working ? 1 : 0)
        }
        .animation(.easeInOut(duration: 0.45), value: activity.working)
    }
}
