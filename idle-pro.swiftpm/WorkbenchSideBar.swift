import SwiftUI
import UIKit
import Combine

// MARK: - Primary side bar: Explorer, Search, Run and Debug

extension ContentView {

    var sideBar: some View {
        LaunchGuard.mark("drawing: side bar")
        return VStack(spacing: 0) {
            switch sideView {
            case .explorer: explorerView
            case .search: searchView
            case .scm: scmView
            case .debug: debugView
            case .liveShare:
                LiveSharePanel(live: live)
            case .extensions:
                ExtensionsPanel(host: extensions, onNew: { newExtension() },
                                onDetails: { m in extensionDetails = m },
                                onOpenSource: { id in openExtensionSource(id) },
                                onDelete: { id in deleteExtension(id) },
                                onCustomize: { m in customizeExtension(m) })
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(VS.sideBar)
        .overlay(alignment: .trailing) { if !VS.modern { VS.border.frame(width: 1) } }
    }

    // "EXPLORER  ···" — the 35 pt title of a view
    func viewTitle<Actions: View>(_ title: String, @ViewBuilder actions: () -> Actions) -> some View {
        HStack(spacing: 2) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(VS.fg)
                .lineLimit(1)
            Spacer(minLength: 4)
            actions()
        }
        .padding(.leading, 20).padding(.trailing, 8)
        .frame(height: VS.titleBarHeight)
    }

    // MARK: Explorer

    private var explorerView: some View {
        VStack(spacing: 0) {
            viewTitle("EXPLORER") {
                MenuButton(id: "explorer.more", alignRight: true, items: explorerMore) { open in
                    Codicon(.ellipsis, size: 16)
                        .frame(width: 22, height: 22)
                        .background(open ? Color(hex: 0x5A5D5E).opacity(0.31) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 5))
                }
                .help("Views and More Actions…")
            }
            SectionHeader(title: ws.folderTitle.uppercased(), open: $explorerOpen) {
                ActionButton(icon: .newFile, help: "New File…") { startInline(.newFile, in: currentFolder) }
                ActionButton(icon: .newFolder, help: "New Folder…") { startInline(.newFolder, in: currentFolder) }
                ActionButton(icon: .refresh, help: "Refresh Explorer") { ws.refresh() }
                ActionButton(icon: .collapseAll, help: "Collapse Folders in Explorer") { ws.collapseAll() }
            }
            if explorerOpen {
                explorerTree
                    .frame(maxHeight: .infinity)
            }
            SectionHeader(title: "OUTLINE", open: $outlineOpen, border: true) { EmptyView() }
            if outlineOpen {
                outlineList
                    .frame(maxHeight: explorerOpen ? CGFloat(220) : CGFloat.infinity)
            }
            SectionHeader(title: "TIMELINE", open: $timelineOpen, border: true) { EmptyView() }
            if timelineOpen {
                timelineList
                    .frame(maxHeight: explorerOpen || outlineOpen ? CGFloat(200) : CGFloat.infinity)
            }
            if !explorerOpen && !outlineOpen && !timelineOpen { Spacer(minLength: 0) }
        }
    }

    private func explorerMore() -> [VSMenuItem] {
        var list: [VSMenuItem] = [
            .item("New File…", "⌘N") { startInline(.newFile, in: "") },
            .item("New Folder…", "⌥⌘N") { startInline(.newFolder, in: "") },
            .separator,
            .item("Open Folder…", "⇧⌘O") { sheet = .folder }
        ]
        if ws.isExternal { list.append(.item("Use Local Folder") { ws.useLocal() }) }
        list += [
            .separator,
            .item("Refresh Explorer") { ws.refresh() },
            .item("Collapse Folders in Explorer") { ws.collapseAll() }
        ]
        return list
    }

    private var explorerTree: some View {
        let gitMap = git.changeMap          // computed once for the whole tree
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let e = inlineEdit, e.kind != .rename, e.folder.isEmpty {
                    inlineRow(depth: 0, folder: e.kind == .newFolder)
                }
                ForEach(ws.tree) { row in
                    treeRow(row, gitMap)
                    if let e = inlineEdit, e.kind != .rename, row.isFolder, e.folder == row.path,
                       ws.expanded.contains(row.path) {
                        inlineRow(depth: row.depth + 1, folder: e.kind == .newFolder)
                    }
                }
                if ws.tree.isEmpty && inlineEdit == nil {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("You have not yet added any files.")
                            .font(.system(size: 13)).foregroundStyle(VS.fg)
                        VSButton(title: "New File") { startInline(.newFile, in: "") }
                        VSButton(title: "Open Folder") { sheet = .folder }
                    }
                    .padding(.horizontal, 20).padding(.vertical, 12)
                }
            }
            .padding(.bottom, 12)
        }
        .scrollIndicators(.automatic)
    }

    @ViewBuilder private func treeRow(_ row: TreeRow, _ gitMap: [String: GitChangeKind]) -> some View {
        if let e = inlineEdit, e.kind == .rename, e.path == row.path {
            inlineRow(depth: row.depth, folder: row.isFolder, path: row.path)
        } else if row.isFolder {
            folderRow(row)
        } else {
            fileRow(row, gitMap[row.path])
        }
    }

    // Indent of a tree level (VS Code: 8 pt per level + the 16 pt twistie)
    private func indent(_ depth: Int) -> CGFloat { 8 + CGFloat(depth) * 8 }

    private func fileRow(_ row: TreeRow, _ gitKind: GitChangeKind?) -> some View {
        let path = row.path
        let selected = ws.activeName == path && activeSpecial == nil
        // like VS Code: errors in red, then the Git colors (modified / untracked) with their letter
        let color: Color = errorFile(path) ? VS.errorFg : (gitKind?.color ?? VS.fg)
        return HStack(spacing: 6) {
            Color.clear.frame(width: 16)
            FileIcon(path: path)
            Text(row.name)
                .font(.system(size: 13))
                .foregroundStyle(color)
                .lineLimit(1)
            Spacer(minLength: 0)
            if errorFile(path) {
                Text("1").font(.system(size: 11)).foregroundStyle(VS.errorFg).padding(.trailing, 12)
            } else if let k = gitKind {
                Text(k.rawValue).font(.system(size: 11)).foregroundStyle(k.color).padding(.trailing, 12)
            }
        }
        .padding(.leading, indent(row.depth))
        .frame(height: VS.rowHeight)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .listRow(selected: selected)
        .onTapGesture {
            activate(path)
            if narrow { withAnimation(.easeInOut(duration: 0.2)) { showSidebar = false } }
        }
        .vsContextMenu { fileMenu(path) }
    }

    private func errorFile(_ path: String) -> Bool {
        py.errorLine != nil && py.errorFile == path
    }

    private func fileMenu(_ path: String) -> [VSMenuItem] {
        var list: [VSMenuItem] = [
            .item("Open") { activate(path) },
            .item("Open to the Side") { openToSide(path) }
        ]
        if SyntaxLanguage.of(path) == .html {
            list.append(.item("Open in Integrated Browser") { BrowserStore.shared.openWorkspaceFile(path, ws: ws) })
        }
        if Workspace.isRunnable(path) {
            list.append(.item(runTitle(path)) {
                activate(path)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { runTapped() }
            })
        }
        list += [
            .separator,
            .item("Share…") { shareFile(path) },
            .item("Share as GitHub Gist") { shareGist(path) },
            .separator,
            .item("Copy Path") { UIPasteboard.general.string = path },
            .separator,
            .item("Rename…") { startInline(.rename, in: Workspace.parent(path), path: path) }
        ]
        let here = Workspace.parent(path)
        if !here.isEmpty {
            list.append(.item("Move to Top Level") { ws.move(path, to: "") })
        }
        for f in ws.folders where f != here {
            list.append(.item("Move to \(f)") { ws.move(path, to: f) })
        }
        list += [.separator, .item("Delete", destructive: true) { fileToDelete = path }]
        return list
    }

    private func folderRow(_ row: TreeRow) -> some View {
        let open = ws.expanded.contains(row.path)
        return HStack(spacing: 0) {
            Codicon(open ? .chevronDown : .chevronRight, size: 16, color: VS.fg)
                .frame(width: 16)
            Text(row.name)
                .font(.system(size: 13))
                .foregroundStyle(VS.fg)
                .lineLimit(1)
                .padding(.leading, 6)
            Spacer(minLength: 0)
        }
        .padding(.leading, indent(row.depth))
        .frame(height: VS.rowHeight)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .listRow(selected: false)
        .onTapGesture { ws.toggleExpanded(row.path) }
        .vsContextMenu {
            [
                .item("New File…") { startInline(.newFile, in: row.path) },
                .item("New Folder…") { startInline(.newFolder, in: row.path) },
                .separator,
                .item("Copy Path") { UIPasteboard.general.string = row.path },
                .separator,
                .item("Rename…") { startInline(.rename, in: Workspace.parent(row.path), path: row.path) },
                .item("Delete", destructive: true) { folderToDelete = row.path }
            ]
        }
    }

    // The text field that appears in the tree for a new file / folder or a rename
    private func inlineRow(depth: Int, folder: Bool, path: String? = nil) -> some View {
        HStack(spacing: 6) {
            if folder {
                Codicon(.chevronRight, size: 16, color: VS.fg)
            } else {
                Color.clear.frame(width: 16)
                FileIcon(path: inlineText.isEmpty ? "x.py" : inlineText)
            }
            InlineNameField(text: $inlineText, onCommit: { commitInline() }, onCancel: { inlineEdit = nil })
        }
        .padding(.leading, indent(depth))
        .padding(.trailing, 8)
        .frame(height: VS.rowHeight)
    }

    // MARK: Outline (functions and classes of the open file) and Timeline (local history)
    
    private var outlineList: some View {
        let file = (activeSpecial == nil) ? ws.activeName : nil
        let w = ws
        return OutlinePanel(file: file,
                            cursor: editor.cursor,
                            content: { file.map { w.content(of: $0) } ?? "" },
                            onGo: { line in goTo(line: line, in: file) })
    }
    
    private var timelineList: some View {
        let file = (activeSpecial == nil) ? ws.activeName : nil
        return TimelinePanel(fileKey: file.map { ws.fileKey($0) },
                             fileName: file,
                             onOpen: { e in if let f = file { compare = TimelineCompare(file: f, entry: e) } },
                             onRestore: { e in if let f = file { restore(e, file: f) } })
    }
    
    // MARK: Search
    
    private var searchView: some View {
        VStack(alignment: .leading, spacing: 0) {
            viewTitle("SEARCH") {
                ActionButton(icon: .refresh, help: "Refresh") { ws.refresh() }
                ActionButton(icon: .clearAll, help: "Clear Search Results", enabled: !searchQuery.isEmpty) {
                    searchQuery = ""
                }
                ActionButton(icon: .collapseAll, help: "Collapse All") {
                    collapsedResults = Set(ws.names)
                }
            }
            SearchBox(text: $searchQuery, matchCase: $searchCase, wholeWord: $searchWord)
                .padding(.leading, 12).padding(.trailing, 10).padding(.bottom, 8)
            SearchResultsPanel(ws: ws, query: searchQuery, matchCase: searchCase, wholeWord: searchWord,
                               collapsed: $collapsedResults,
                               onGo: { line, file in goTo(line: line, in: file) })
        }
    }
    
    // MARK: Run and Debug

    @ViewBuilder private var debugView: some View {
        viewTitle("RUN AND DEBUG") {
            if py.debug != nil {
                ActionButton(icon: .debugStop, help: "Stop (⇧F5)", color: VS.debugRed) { py.stop() }
            }
        }
        if let d = py.debug {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(title: "VARIABLES", open: $varsOpen) { EmptyView() }
                    if varsOpen {
                        if !d.locals.isEmpty {
                            scopeRow("Locals", open: $localsOpen)
                            if localsOpen { ForEach(d.locals) { v in variableRow(v) } }
                        }
                        scopeRow("Globals", open: $globalsOpen)
                        if globalsOpen { ForEach(d.globals) { v in variableRow(v) } }
                    }
                    SectionHeader(title: "CALL STACK", open: $stackOpen, border: true) { EmptyView() }
                    if stackOpen {
                        ForEach(Array(d.stack.enumerated()), id: \.offset) { pair in
                            stackRow(pair.element, top: pair.offset == 0)
                        }
                    }
                    breakpointsSection
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                VSButton(title: "Run and Debug", wide: true, enabled: canDebugActive) { debugTapped() }
                Text("Click in the margin next to the line numbers to set a breakpoint (red dot), then press Run and Debug (F5). The program stops there and you can look at its variables.")
                    .font(.system(size: 13)).foregroundStyle(VS.fg)
                    .fixedSize(horizontal: false, vertical: true)
                VSButton(title: runTitle(ws.activeName), wide: true, secondary: true, enabled: canRunActive) { runTapped() }
                if settings.vizEnabled {
                    VSButton(title: "Visualize Step by Step", wide: true, secondary: true, enabled: canDebugActive) {
                        visualizeTapped()
                    }
                }
            }
            .padding(.horizontal, 20).padding(.top, 4)
            breakpointsSection
                .padding(.top, 16)
            Spacer(minLength: 0)
        }
    }

    private var breakpointsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "BREAKPOINTS", open: $bpOpen, border: true) {
                ActionButton(icon: .closeAll, help: "Remove All Breakpoints", enabled: !ws.breakpoints.isEmpty) {
                    ws.breakpoints = [:]
                }
            }
            if bpOpen, let n = ws.activeName {
                ForEach(ws.bps(for: n).sorted(), id: \.self) { line in
                    HStack(spacing: 6) {
                        Circle().fill(VS.breakpoint).frame(width: 10, height: 10).frame(width: 16)
                        Text(Workspace.displayName(n)).font(.system(size: 13)).foregroundStyle(VS.fg)
                        Text(Workspace.parent(n)).font(.system(size: 12)).foregroundStyle(VS.descFg)
                        Spacer(minLength: 0)
                        Text("\(line)")
                            .font(.system(size: 11))
                            .foregroundStyle(VS.fg)
                            .padding(.horizontal, 6)
                            .background(Color(hex: 0x616161), in: Capsule())
                            .padding(.trailing, 10)
                    }
                    .padding(.leading, 20)
                    .frame(height: VS.rowHeight)
                    .contentShape(Rectangle())
                    .listRow(selected: false)
                    .onTapGesture { goTo(line: line, in: n) }
                    .vsContextMenu { [.item("Remove Breakpoint") { ws.toggleBreakpoint(n, line: line) }] }
                }
            }
        }
    }

    private func scopeRow(_ title: String, open: Binding<Bool>) -> some View {
        HStack(spacing: 0) {
            Codicon(open.wrappedValue ? .chevronDown : .chevronRight, size: 16, color: VS.fg)
            Text(title).font(.system(size: 13)).foregroundStyle(VS.fg).padding(.leading, 4)
            Spacer(minLength: 0)
        }
        .padding(.leading, 8)
        .frame(height: VS.rowHeight)
        .contentShape(Rectangle())
        .listRow(selected: false)
        .onTapGesture { open.wrappedValue.toggle() }
    }

    private func variableRow(_ v: DebugVar) -> some View {
        HStack(spacing: 0) {
            Text(v.name).foregroundStyle(Color(hex: 0xC586C0))
            Text(": ").foregroundStyle(VS.fg)
            Text(v.value).foregroundStyle(valueColor(v))
            Spacer(minLength: 0)
        }
        .font(MonoFont.font(12))
        .lineLimit(1)
        .padding(.leading, 8 + 16 + 12)
        .frame(height: VS.rowHeight)
        .contentShape(Rectangle())
        .listRow(selected: false)
        .help("\(v.name): \(v.type) = \(v.value)")
        .vsContextMenu {
            [.item("Copy Value") { UIPasteboard.general.string = v.value },
             .item("Copy as Expression") { UIPasteboard.general.string = v.name }]
        }
    }

    // debugTokenExpression colors of VS Code
    private func valueColor(_ v: DebugVar) -> Color {
        switch v.type {
        case "str": return Color(hex: 0xCE9178)
        case "int", "float", "complex": return Color(hex: 0xB5CEA8)
        case "bool", "NoneType": return Color(hex: 0x4E94CE)
        default: return VS.fg
        }
    }

    private func stackRow(_ f: DebugFrame, top: Bool) -> some View {
        HStack(spacing: 6) {
            Codicon(top ? .debugStackframe : .circleFilled, size: 14, color: top ? Color(hex: 0xFFCC00) : Color.clear)
            Text(f.name).font(.system(size: 13)).foregroundStyle(VS.fg).lineLimit(1)
            Spacer(minLength: 4)
            Text("\(py.debugFile.map { Workspace.displayName($0) } ?? "")  \(f.line)")
                .font(.system(size: 12))
                .foregroundStyle(VS.descFg)
                .padding(.trailing, 10)
        }
        .padding(.leading, 20)
        .frame(height: VS.rowHeight)
        .background(top ? Color(hex: 0xFFFF00).opacity(0.12) : Color.clear)
        .contentShape(Rectangle())
        .listRow(selected: false)
        .onTapGesture { goTo(line: f.line, in: py.debugFile) }
    }
}

// MARK: - Pieces of the side bar

// "⌄ SECTION     actions" — 22 pt, bold 11 pt, like the pane headers of VS Code
struct SectionHeader<Actions: View>: View {
    let title: String
    @Binding var open: Bool
    var border = false
    @ViewBuilder let actions: () -> Actions
    @State private var hover = false

    var body: some View {
        HStack(spacing: 2) {
            Codicon(open ? .chevronDown : .chevronRight, size: 16, color: VS.fg)
            Text(title)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(VS.fg)
                .lineLimit(1)
            Spacer(minLength: 4)
            HStack(spacing: 2) { actions() }
                .opacity(hover && open ? 1 : 0)
        }
        .padding(.leading, 2).padding(.trailing, 8)
        .frame(height: VS.rowHeight)
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.easeInOut(duration: 0.12)) { open.toggle() } }
        .overlay(alignment: .top) { if border { VS.border.frame(height: 1) } }
        .onHover { hover = $0 }
    }
}

// The blue (or secondary) buttons of VS Code: 26 pt high, 2 pt corners
struct VSButton: View {
    let title: String
    var wide = false
    var secondary = false
    var enabled = true
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(secondary ? VS.fg : Color.white)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(maxWidth: wide ? .infinity : nil)
                .frame(height: 26)
                .background(background, in: RoundedRectangle(cornerRadius: 2))
                .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color.white.opacity(secondary ? 0.15 : 0.1), lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
        .onHover { hover = $0 }
    }

    private var background: Color {
        if secondary { return hover ? Color(hex: 0x2B2B2B) : Color(hex: 0x313131) }
        return hover ? Color(hex: 0x026EC1) : VS.accent
    }
}

// The input box of the Search view, with the Aa / ab toggles
struct SearchBox: View {
    @Binding var text: String
    @Binding var matchCase: Bool
    @Binding var wholeWord: Bool
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 2) {
            TextField("", text: $text, prompt: Text("Search").foregroundStyle(Color(hex: 0x989898)))
                .font(.system(size: 13))
                .foregroundStyle(VS.fg)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focused)
                .padding(.leading, 6)
            toggle(.caseSensitive, "Match Case", $matchCase)
            toggle(.wholeWord, "Match Whole Word", $wholeWord)
        }
        .padding(.trailing, 3)
        .frame(height: 26)
        .background(VS.input, in: RoundedRectangle(cornerRadius: 2))
        .overlay(RoundedRectangle(cornerRadius: 2).stroke(focused ? VS.accent : VS.inputBorder, lineWidth: 1))
        .onAppear { DispatchQueue.main.async { focused = true } }
    }

    private func toggle(_ icon: CI, _ help: String, _ on: Binding<Bool>) -> some View {
        Button { on.wrappedValue.toggle() } label: {
            Codicon(icon, size: 16, color: VS.fg)
                .frame(width: 20, height: 20)
                .background(on.wrappedValue ? Color(hex: 0x2489DB).opacity(0.51) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 3))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(on.wrappedValue ? Color(hex: 0x2488DB) : Color.clear,
                                                                  lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// The rename / new-file box inside the tree: Return (or clicking elsewhere) confirms, Esc cancels
struct InlineNameField: View {
    @Binding var text: String
    let onCommit: () -> Void
    let onCancel: () -> Void
    @FocusState private var focused: Bool
    @State private var didFocus = false

    var body: some View {
        TextField("", text: $text)
            .font(.system(size: 13))
            .foregroundStyle(VS.fg)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($focused)
            .submitLabel(.done)
            .onSubmit(onCommit)
            .padding(.horizontal, 3)
            .frame(height: 20)
            .background(VS.input)
            .overlay(Rectangle().stroke(VS.accent, lineWidth: 1))
            .onAppear { DispatchQueue.main.async { focused = true; didFocus = true } }
            .onChange(of: focused) { _, f in if !f && didFocus { onCommit() } }
            .onKeyPress(.escape) { onCancel(); return .handled }
    }
}

// MARK: - Outline (own view: the file is read again only when it's useful, not at every redraw)

struct OutlineSymbol: Hashable {
    let name: String
    let line: Int
    let isClass: Bool
    let indent: Int
    
    static func parse(_ text: String) -> [OutlineSymbol] {
        var out: [OutlineSymbol] = []
        for (i, raw) in text.components(separatedBy: "\n").enumerated() {
            let spaces = raw.prefix { $0 == " " }.count
            let t = raw.trimmingCharacters(in: .whitespaces)
            for (kw, isClass) in [("def ", false), ("async def ", false), ("class ", true)] where t.hasPrefix(kw) {
                let rest = t.dropFirst(kw.count)
                let name = String(rest.prefix { $0.isLetter || $0.isNumber || $0 == "_" })
                if !name.isEmpty { out.append(OutlineSymbol(name: name, line: i + 1, isClass: isClass, indent: spaces / 4)) }
            }
        }
        return out
    }
}

struct OutlinePanel: View {
    let file: String?
    @ObservedObject var cursor: CursorStatus
    let content: () -> String
    let onGo: (Int) -> Void
    @State private var symbols: [OutlineSymbol] = []
    
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if symbols.isEmpty {
                    Text(file == nil ? "There are no editors open that can provide outline information."
                         : "No symbols found in document '\(Workspace.displayName(file ?? ""))'")
                        .font(.system(size: 13)).foregroundStyle(VS.descFg)
                        .padding(.horizontal, 20).padding(.vertical, 8)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(symbols, id: \.self) { s in
                    HStack(spacing: 6) {
                        Codicon(s.isClass ? .symbolClass : .symbolMethod, size: 16,
                                color: s.isClass ? Color(hex: 0xEE9D28) : Color(hex: 0xB180D7))
                        Text(s.name).font(.system(size: 13)).foregroundStyle(VS.fg).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, 8 + 16 + CGFloat(s.indent) * 8)
                    .frame(height: VS.rowHeight)
                    .contentShape(Rectangle())
                    .listRow(selected: false)
                    .onTapGesture { onGo(s.line) }
                }
            }
        }
        .onAppear { refresh() }
        .onChange(of: file) { _, _ in refresh() }
        // after typing: when the cursor changes line, half a second later
        .onReceive(cursor.$line.removeDuplicates()
            .debounce(for: .milliseconds(500), scheduler: RunLoop.main)) { _ in refresh() }
    }
    
    private func refresh() {
        guard let f = file, Workspace.isPython(f) else {
            if !symbols.isEmpty { symbols = [] }
            return
        }
        let s = OutlineSymbol.parse(content())
        if s != symbols { symbols = s }
    }
}

// MARK: - Search results (computed 150 ms after the last change of the query)

struct SearchHit: Identifiable {
    let file: String
    let line: Int
    let text: String
    let range: Range<String.Index>
    var id: String { "\(file):\(line):\(range.lowerBound.utf16Offset(in: text))" }
}

struct SearchGroup { let file: String; let hits: [SearchHit] }

enum WorkspaceSearch {
    static func run(_ ws: Workspace, _ q: String, matchCase: Bool, wholeWord: Bool) -> [SearchGroup] {
        guard !q.isEmpty else { return [] }
        var groups: [SearchGroup] = []
        var total = 0
        let files = ws.allTextFiles()
        let opts: String.CompareOptions = matchCase ? [] : [.caseInsensitive]
        for name in ws.names {
            guard let content = files[name] else { continue }
            var hits: [SearchHit] = []
            for (i, line) in content.components(separatedBy: "\n").enumerated() {
                var from = line.startIndex
                while from < line.endIndex, let r = line.range(of: q, options: opts, range: from..<line.endIndex) {
                    if !wholeWord || isWholeWord(line, r) {
                        hits.append(SearchHit(file: name, line: i + 1, text: line, range: r))
                        total += 1
                    }
                    from = r.upperBound
                    if total > 2000 { break }
                }
            }
            if !hits.isEmpty { groups.append(SearchGroup(file: name, hits: hits)) }
            if total > 2000 { break }
        }
        return groups
    }
    
    private static func isWholeWord(_ s: String, _ r: Range<String.Index>) -> Bool {
        func word(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "_" }
        let before = r.lowerBound > s.startIndex ? s[s.index(before: r.lowerBound)] : " "
        let after = r.upperBound < s.endIndex ? s[r.upperBound] : " "
        return !word(before) && !word(after)
    }
}

struct SearchResultsPanel: View {
    let ws: Workspace
    let query: String
    let matchCase: Bool
    let wholeWord: Bool
    @Binding var collapsed: Set<String>
    let onGo: (Int, String) -> Void
    @State private var groups: [SearchGroup] = []
    @State private var searched = ""
    
    private var key: String { "\(query)|\(matchCase)|\(wholeWord)" }
    
    var body: some View {
        let count = groups.reduce(0) { $0 + $1.hits.count }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if !query.isEmpty && searched == key {
                    Text(count == 0 ? "No results found. Review your settings for configured exclusions and check your gitignore files."
                         : "\(count) result\(count == 1 ? "" : "s") in \(groups.count) file\(groups.count == 1 ? "" : "s")")
                        .font(.system(size: 13))
                        .foregroundStyle(VS.descFg)
                        .padding(.horizontal, 22).padding(.bottom, 6)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(groups, id: \.file) { g in
                    groupRow(g)
                    if !collapsed.contains(g.file) {
                        ForEach(g.hits) { h in hitRow(h) }
                    }
                }
            }
            .padding(.bottom, 12)
        }
        .task(id: key) {
            if !query.isEmpty { try? await Task.sleep(nanoseconds: 150_000_000) }
            if Task.isCancelled { return }
            groups = WorkspaceSearch.run(ws, query, matchCase: matchCase, wholeWord: wholeWord)
            searched = key
        }
    }
    
    private func groupRow(_ g: SearchGroup) -> some View {
        let open = !collapsed.contains(g.file)
        let dir = Workspace.parent(g.file)
        return HStack(spacing: 6) {
            Codicon(open ? .chevronDown : .chevronRight, size: 16, color: VS.fg)
            FileIcon(path: g.file)
            Text(Workspace.displayName(g.file)).font(.system(size: 13)).foregroundStyle(VS.fg).lineLimit(1)
            if !dir.isEmpty {
                Text(dir).font(.system(size: 12)).foregroundStyle(VS.descFg).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text("\(g.hits.count)")
                .font(.system(size: 11))
                .foregroundStyle(Color(hex: 0xF8F8F8))
                .padding(.horizontal, 6)
                .frame(minWidth: 18, minHeight: 18)
                .background(Color(hex: 0x616161), in: Capsule())
                .padding(.trailing, 10)
        }
        .padding(.leading, 8)
        .frame(height: VS.rowHeight)
        .contentShape(Rectangle())
        .listRow(selected: false)
        .onTapGesture {
            if open { collapsed.insert(g.file) } else { collapsed.remove(g.file) }
        }
    }
    
    private func hitRow(_ h: SearchHit) -> some View {
        // A piece of the line around the match, with the match highlighted
        let lead = h.text[..<h.range.lowerBound]
        let trimmedLead = String(lead.drop { $0 == " " || $0 == "\t" }.suffix(30))
        let match = String(h.text[h.range])
        let tail = String(h.text[h.range.upperBound...].prefix(80))
        var a = AttributedString(trimmedLead)
        a.foregroundColor = VS.fg
        var m = AttributedString(match)
        m.backgroundColor = Color(hex: 0xEA5C00).opacity(0.33)
        m.foregroundColor = Color.white
        var t = AttributedString(tail)
        t.foregroundColor = VS.fg
        return HStack(spacing: 0) {
            Text(a + m + t).font(.system(size: 13)).lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.leading, 8 + 16 + 22)
        .frame(height: VS.rowHeight)
        .contentShape(Rectangle())
        .listRow(selected: false)
        .onTapGesture { onGo(h.line, h.file) }
    }
}
