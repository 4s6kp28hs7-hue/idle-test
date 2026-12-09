import SwiftUI
import UIKit
import Combine
import UniformTypeIdentifiers

// MARK: - Editor group, panel, secondary side bar

extension ContentView {

    // MARK: Editor groups
    
    // One group, or the groups side by side / one above the other / in a 2x2 grid
    var editorGroup: some View {
        LaunchGuard.mark("drawing: editor")
        return AnyView(editorGrid)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(VS.editor)
            .overlay(alignment: .top) { debugToolbar }
    }
    
    @ViewBuilder private var debugToolbar: some View {
        if py.debug != nil || (py.running && py.debugFile != nil) {
            DebugToolbar(paused: py.debug != nil, canStepBack: py.debug?.canStepBack ?? false) { cmd in
                if cmd == "stop" {
                    py.stop()
                } else if cmd == "restart" {
                    py.stop()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { debugTapped() }
                } else {
                    py.debugCommand(cmd)
                }
            }
            .padding(.top, 4)
        }
    }
    
    @ViewBuilder private var editorGrid: some View {
        let n = groups.count
        if n <= 1 {
            groupPane(0)
        } else if editorLayout == .grid && n == 4 {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    groupPane(0)
                    groupDivider(vertical: true)
                    groupPane(1)
                }
                groupDivider(vertical: false)
                HStack(spacing: 0) {
                    groupPane(2)
                    groupDivider(vertical: true)
                    groupPane(3)
                }
            }
        } else if editorLayout == .twoRows {
            VStack(spacing: 0) {
                ForEach(Array(groups.enumerated()), id: \.element.id) { pair in
                    if pair.offset > 0 { groupDivider(vertical: false) }
                    groupPane(pair.offset)
                }
            }
        } else {
            HStack(spacing: 0) {
                ForEach(Array(groups.enumerated()), id: \.element.id) { pair in
                    if pair.offset > 0 { groupDivider(vertical: true) }
                    groupPane(pair.offset)
                }
            }
        }
    }
    
    // editorGroup.border of VS Code
    private func groupDivider(vertical: Bool) -> some View {
        Rectangle()
            .fill(VS.border)
            .frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
    
    // Pieces wrapped in AnyView: the type of the whole editor (every kind of tab, panel, overlay)
    // had grown so deep that Swift ran out of stack while building it at launch (a crash in
    // groupPane, "stack size exceeded"); AnyView cuts the type into small pieces
    private func groupPane(_ i: Int) -> AnyView {
        let focused = i == focusedGroup
        let names = openNames(of: i)
        let active = activeName(of: i)
        let special: SpecialTab? = activeSpecial(of: i)
        let hasTabs = !names.isEmpty || hasSpecials(i)
        return AnyView(VStack(spacing: 0) {
            if hasTabs {
                AnyView(tabsBar(i, names: names, active: active, focused: focused))
                if special == nil, let n = active { AnyView(breadcrumbs(n, focused: focused)) }
            }
            AnyView(groupContent(i, name: active, special: special, focused: focused))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(VS.editor)
        .overlay {
            // a tab dragged over the group (editorGroup.dropBackground)
            if dropTarget == i {
                Color(hex: 0x53595D).opacity(0.5).allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded { focusGroup(i) }))
    }

    // MARK: Tabs (35 pt)

    private func tabsBar(_ i: Int, names: [String], active: String?, focused: Bool) -> some View {
        HStack(spacing: 0) {
            // The tabs take all the room up to the editor actions, and scroll when they don't fit
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(names, id: \.self) { n in
                            fileTab(n, group: i, active: active, focused: focused)
                        }
                        ForEach(specials(of: i)) { s in
                            specialTab(s, group: i, focused: focused)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onChange(of: active) { _, n in
                    if let n = n { withAnimation { proxy.scrollTo(n) } }
                }
                .onAppear {
                    if let n = active { proxy.scrollTo(n) }
                }
            }
            .layoutPriority(1)
            if LaunchOptions.current.newTabButton { newTabButton(i) }
            editorActions(i, focused: focused)
                .padding(.horizontal, 6)
                .frame(maxHeight: .infinity)
                .fixedSize(horizontal: true, vertical: false)
        }
        .frame(height: VS.tabHeight)
        // the line under the inactive tabs and the empty part of the bar (the active tab covers it)
        .background(alignment: .bottom) { VS.border.frame(height: 1) }
        .background(VS.tabsBar)
        .onDrop(of: [UTType.plainText], isTargeted: dropBinding(i)) { providers in
            acceptTabDrop(providers, to: i)
        }
    }
    
    // Cheat Sheet, Keyboard Shortcuts, settings.json…: a tab like the others (drag, split, long press)
    private func specialTab(_ s: SpecialTab, group i: Int, focused: Bool) -> some View {
        EditorTab(title: s == .browser ? (BrowserStore.shared.active?.displayTitle ?? s.title) : s.title,
                  active: activeSpecial(of: i) == s, hasError: false,
                  groupFocused: focused,
                  icon: { Codicon(s.icon, size: 16, color: VS.fg) },
                  onSelect: {
                      focusGroup(i)
                      activeSpecial = s
                  },
                  onClose: { closeSpecial(s, in: i) })
            .id(s.rawValue)
            .onDrag { EditorTabDrag.provider(group: i, name: "special:" + s.rawValue) }
            .vsContextMenu { specialTabMenu(s, group: i) }
    }

    private func specialTabMenu(_ s: SpecialTab, group i: Int) -> [VSMenuItem] {
        var list: [VSMenuItem] = []
        list.append(.item("Close", "⌘W") { closeSpecial(s, in: i) })
        list.append(.item("Close Others", enabled: openNames(of: i).count + specials(of: i).count > 1) {
            for o in specials(of: i) where o != s { closeSpecial(o, in: i) }
            closeTabs(openNames(of: i), in: i)
        })
        list.append(.separator)
        list.append(.item("Split Right") { specialToSide(s, from: i) })
        if groups.count > 1 {
            list.append(.item("Move into Next Group", enabled: i + 1 < groups.count) { moveSpecial(s, from: i, to: i + 1) })
            list.append(.item("Move into Previous Group", enabled: i > 0) { moveSpecial(s, from: i, to: i - 1) })
        }
        return list
    }

    private func fileTab(_ n: String, group i: Int, active: String?, focused: Bool) -> some View {
        let isActive = activeSpecial(of: i) == nil && active == n
        return EditorTab(title: Workspace.displayName(n),
                         active: isActive,
                         hasError: py.errorLine != nil && py.errorFile == n,
                         groupFocused: focused,
                         icon: { FileIcon(path: n) },
                         onSelect: { selectTab(n, in: i) },
                         onClose: { closeTab(n, in: i) })
            .id(n)
            .onDrag { EditorTabDrag.provider(group: i, name: n) }
            .vsContextMenu { tabMenu(n, group: i) }
    }
    
    // MARK: Dragging tabs between groups
    
    private func dropBinding(_ i: Int) -> Binding<Bool> {
        Binding(get: { dropTarget == i },
                set: { on in
            if on { dropTarget = i } else if dropTarget == i { dropTarget = nil }
        })
    }
    
    private func acceptTabDrop(_ providers: [NSItemProvider], to i: Int) -> Bool {
        // the item keeps its name in the drag; if it gets lost, the text "group\nfile" says it all the same
        guard let p = providers.first(where: { $0.suggestedName == EditorTabDrag.name })
                ?? providers.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else { return false }
        _ = p.loadObject(ofClass: NSString.self) { obj, _ in
            guard let s = obj as? String, let tab = EditorTabDrag.parse(s) else { return }
            DispatchQueue.main.async {
                dropTarget = nil
                if tab.name.hasPrefix("special:"), let s = SpecialTab(rawValue: String(tab.name.dropFirst(8))) {
                    moveSpecial(s, from: tab.group, to: i)
                } else {
                    moveTab(tab.name, from: tab.group, to: i)
                }
            }
        }
        return true
    }
    
    private func tabMenu(_ n: String, group i: Int) -> [VSMenuItem] {
        let names = openNames(of: i)
        var list: [VSMenuItem] = []
        list.append(.item("Close", "⌘W") { closeTab(n, in: i) })
        list.append(.item("Close Others", enabled: names.count > 1) {
            closeTabs(names.filter { $0 != n }, in: i)
        })
        list.append(.item("Close All") { closeTabs(names, in: i) })
        list.append(.separator)
        list.append(.item("Split Right") { openToSide(n, from: i) })
        if groups.count > 1 {
            list.append(.item("Move into Next Group", enabled: i + 1 < groups.count) { moveTab(n, from: i, to: i + 1) })
            list.append(.item("Move into Previous Group", enabled: i > 0) { moveTab(n, from: i, to: i - 1) })
        }
        list.append(.separator)
        if SyntaxLanguage.of(n) == .html {
            list.append(.item("Open in Integrated Browser") { BrowserStore.shared.openWorkspaceFile(n, ws: ws) })
        }
        list.append(.item("Copy Path") { UIPasteboard.general.string = n })
        list.append(.item("Reveal in Explorer View") {
            ws.reveal(n)
            sideView = .explorer
            withAnimation { showSidebar = true }
        })
        list.append(.separator)
        list.append(.item("Share…") { shareFile(n) })
        return list
    }

    // Run ▷ ⌄ · split (PDF) · ··· — the editor actions at the right of the tabs
    // "+" after the tabs (like the new-tab button of VS Code): a new file, Markdown, notebook, chat, page
    private func newTabButton(_ i: Int) -> some View {
        MenuButton(id: "editor.new.\(i)", items: { newTabMenu(i) }) { open in
            Codicon(.add, size: 16)
                .frame(width: 26, height: 26)
                .background(open ? Color(hex: 0x5A5D5E).opacity(0.31) : Color.clear, in: RoundedRectangle(cornerRadius: 5))
        }
        .help("New…")
        .padding(.leading, 2)
    }

    private func newTabMenu(_ i: Int) -> [VSMenuItem] {
        let w = ws
        let folder = ws.activeName.map(Workspace.parent) ?? ""
        var m: [VSMenuItem] = []
        m.append(.item("Python File") { focusGroup(i); w.newUntitled("py", in: folder) })
        m.append(.item("Markdown File") { focusGroup(i); w.newUntitled("md", text: "# Title\n\n", in: folder) })
        m.append(.item("Jupyter Notebook") { focusGroup(i); w.newNotebook(in: folder) })
        m.append(.item("Web Page (HTML)") {
            focusGroup(i)
            w.newUntitled("html", text: "<!DOCTYPE html>\n<html>\n<head>\n  <meta charset=\"utf-8\">\n  <title>Page</title>\n</head>\n<body>\n  \n</body>\n</html>\n", in: folder)
        })
        m.append(.item("Text File") { focusGroup(i); w.newUntitled("txt", in: folder) })
        m.append(.separator)
        m.append(.item("Chat with Claude") {
            chat.newChat()
            chat.showConnector = false
            if !showChat { toggleChat() }
        })
        m.append(.item("Browser Tab") {
            focusGroup(i)
            BrowserStore.shared.newPage()
            openSpecial(.browser)
        })
        m.append(.separator)
        m.append(.item("New File…", "⌘N") { perform(.newFile) })
        return m
    }

    private func editorActions(_ i: Int, focused: Bool) -> some View {
        HStack(spacing: 2) {
            if focused && activeSpecial == nil, let n = ws.activeName,
               remote.isConnected ? RemoteSession.runCommand(for: n) != nil : Workspace.isRunnable(n) {
                runAction
            }
            if focused && activeSpecial == nil, let n = ws.activeName, isWebFile(n) {
                ActionButton(icon: .openPreview, help: "Show Preview", active: showPreview) {
                    if showPreview { closeLivePreview() } else { showLivePreview() }
                }
            }
            if focused && settings.pdfEnabled && activeSpecial == nil && ws.activeName != nil {
                ActionButton(icon: .splitHorizontal, help: "Open PDF to the Side (⌥⌘B)", active: showPDF) {
                    perform(.togglePDF)
                }
            }
            MenuButton(id: "editor.more.\(i)", alignRight: true, items: { editorMoreMenu(i) }) { open in
                Codicon(.ellipsis, size: 16)
                    .frame(width: 22, height: 22)
                    .background(open ? Color(hex: 0x5A5D5E).opacity(0.31) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 5))
            }
            .help("More Actions…")
        }
    }

    @ViewBuilder private var runAction: some View {
        if remote.running {
            ActionButton(icon: .debugStop, help: "Stop (⇧F5)", color: VS.debugRed) { remote.stop() }
        } else if py.running {
            ActionButton(icon: .debugStop, help: "Stop (⇧F5)", color: VS.debugRed) { py.stop() }
        } else if py.loadFailed {
            ActionButton(icon: .refresh, help: "Python couldn't be loaded: retry", color: VS.warningFg) { py.reload() }
        } else {
            HStack(spacing: 0) {
                ActionButton(icon: .play, help: runTitle(ws.activeName) + " (⌘R)", enabled: canRunActive) { runTapped() }
                MenuButton(id: "editor.run", alignRight: true, items: runMenu) { open in
                    Codicon(.chevronDown, size: 14, color: canRunActive ? VS.fg : VS.fg.opacity(0.4))
                        .frame(width: 16, height: 22)
                        .background(open ? Color(hex: 0x5A5D5E).opacity(0.31) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 5))
                }
            }
        }
    }

    private func runMenu() -> [VSMenuItem] {
        var list: [VSMenuItem] = [
            .item(runTitle(ws.activeName), "⌘R", enabled: canRunActive) { runTapped() },
            .item("Debug Python File", "F5", enabled: canDebugActive) { debugTapped() }
        ]
        if settings.vizEnabled {
            list.append(.item("Visualize Step by Step", "⌥⌘V", enabled: canDebugActive) { visualizeTapped() })
        }
        return list
    }

    private func editorMoreMenu(_ i: Int) -> [VSMenuItem] {
        var list: [VSMenuItem] = []
        let focused = i == focusedGroup
        if focused && ws.activeName != nil && activeSpecial == nil {
            list.append(.item("Find", "⌘F") {
                editor.textView?.becomeFirstResponder()
                editor.textView?.findInteraction?.presentFindNavigator(showingReplace: false)
            })
            list.append(.item("Share…") { shareFile() })
            list.append(.separator)
        }
        list.append(.item("Split Editor", "⌘\\") {
            focusGroup(i)
            splitEditor()
        })
        if groups.count > 1 {
            list.append(.item("Close Group") { closeGroup(i) })
        }
        list.append(.separator)
        for l in EditorLayout.allCases {
            list.append(.item("Layout: \(l.title)", checked: editorLayout == l) { setLayout(l) })
        }
        list.append(.separator)
        list.append(.item("Symbol Bar (touch)", checked: showSymbols) { perform(.toggleSymbols) })
        list.append(.separator)
        let names = openNames(of: i)
        let canClose = !names.isEmpty || hasSpecials(i)
        list.append(.item("Close All", enabled: canClose) {
            for sp in specials(of: i) { closeSpecial(sp, in: i) }
            closeTabs(names, in: i)
        })
        return list
    }

    // MARK: Breadcrumbs (22 pt)
    
    // A group that is not focused doesn't follow the cursor (it shows the file only)
    static let restingCursor = CursorStatus()
    
    private func breadcrumbs(_ n: String, focused: Bool) -> some View {
        let w = ws
        return Breadcrumbs(folder: ws.folderTitle, path: n,
                           cursor: focused ? editor.cursor : ContentView.restingCursor,
                           content: { w.content(of: n) })
    }
    
    // MARK: Editor content

    @ViewBuilder private func groupContent(_ i: Int, name: String?, special: SpecialTab?, focused: Bool) -> some View {
        let _ = LaunchGuard.mark("drawing: editor content")
        if let s = special {
            switch s {
            case .settings: SettingsOverlay(embedded: true, onOpen: { openSpecial($0) }) { closeSpecial(.settings) }
            case .cheatSheet: CheatSheetOverlay(embedded: true) { closeSpecial(.cheatSheet) }
            case .keybindings: KeyboardShortcutsView { openSpecial(.keybindingsJSON) }
            case .settingsJSON:
                JSONFileTab(fileName: "settings.json", load: { SettingsJSON.export() },
                            save: { SettingsJSON.apply($0) })
            case .keybindingsJSON:
                JSONFileTab(fileName: "keybindings.json", load: { Keybindings.shared.json() },
                            save: { Keybindings.shared.apply(json: $0) })
            case .browser:
                BrowserView(store: BrowserStore.shared, onAddToChat: { text in
                    chat.attach("Browser page", text)
                    if !showChat { toggleChat() }
                })
            }
        } else if let name = name, Workspace.ext(name) == "ipynb" {
            // Jupyter notebook: cells, outputs, its own variables
            NotebookHost(name: name, ws: ws, py: py)
                .id("nb#\(name)#\(ws.reloadToken)")
                .simultaneousGesture(TapGesture().onEnded { focusGroup(i) })
        } else if let name = name {
            VStack(spacing: 0) {
                AnyView(codeEditor(name, group: i, focused: focused))
                if showSymbols && focused { AnyView(symbolBar) }
            }
        } else {
            watermark
                .onDrop(of: [UTType.plainText], isTargeted: dropBinding(i)) { providers in
                    acceptTabDrop(providers, to: i)
                }
        }
    }

    private func codeEditor(_ name: String, group i: Int, focused: Bool) -> some View {
        LaunchGuard.mark("drawing: code editor")
        let gid = groups.indices.contains(i) ? groups[i].id.uuidString : "0"
        return CodeEditor(text: ws.binding(for: name),
                   breakpoints: ws.bps(for: name),
                   currentLine: py.debugFile == name ? py.debug?.line : nil,
                   errorLine: py.errorFile == name ? py.errorLine : nil,
                   readOnly: py.debugFile == name || live.readOnly,
                   plainText: !Workspace.isPython(name),
                   language: SyntaxLanguage.of(name),
                   inlineNotes: lint.notes(ws.fileKey(name)).merging(extensions.notes(for: name)) { _, e in e }
                       .merging(live.notes(for: name)) { a, _ in a }
                       .merging(claudeActivity.notes(for: name)) { _, c in c },
                   controller: editor,
                   onToggleBreakpoint: { line in ws.toggleBreakpoint(name, line: line) },
                   onEditingChange: { editing in handleEditing(editing) },
                   onEdit: {
            if py.errorFile == name { py.clearError() }
            if Workspace.isPython(name) { lint.schedule(ws.fileKey(name), ws.content(of: name), py) }
            let w = ws
            LocalHistory.shared.noteEdit(w.fileKey(name)) { w.content(of: name) }
            CodingStats.shared.noteActivity()
            git.scheduleStatus(w)
        },
                   focused: focused,
                   onFocus: { focusGroup(i) },
                   gitBase: git.isLinked ? git.headText(name) : nil)
        .id("\(gid)#\(name)#\(ws.reloadToken)")
    }

    // The empty editor: the list of shortcuts of VS Code (without its logo)
    private var watermark: some View {
        VStack(spacing: 0) {
            Spacer()
            PythonLogo(size: 120)
                .saturation(0)
                .opacity(0.08)
                .padding(.bottom, 36)
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                watermarkRow("Show All Commands", "⇧ ⌘ P")
                watermarkRow("Go to File", "⌘ P")
                watermarkRow("Find in Files", "⇧ ⌘ F")
                watermarkRow("Start Debugging", "F5")
                watermarkRow("Toggle Terminal", "⌘ J")
                watermarkRow("New File", "⌘ N")
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func watermarkRow(_ title: String, _ keys: String) -> some View {
        GridRow {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(VS.fg.opacity(0.6))
                .gridColumnAlignment(.trailing)
            HStack(spacing: 3) {
                ForEach(keys.split(separator: " ").map(String.init), id: \.self) { k in
                    KeyCap(text: k)
                }
            }
        }
    }

    // MARK: Symbol bar (for touch typing; off by default when a keyboard is attached)

    private static let symbolKeys: [(String, String, Int)] = [
        ("⇥", "    ", 0), ("( )", "()", 1), ("[ ]", "[]", 1), ("{ }", "{}", 1),
        ("\" \"", "\"\"", 1), ("' '", "''", 1), (":", ":", 0), ("#", "#", 0),
        ("=", "=", 0), ("_", "_", 0), ("+", "+", 0), ("-", "-", 0), ("*", "*", 0),
        ("/", "/", 0), ("<", "<", 0), (">", ">", 0), (",", ",", 0), (".", ".", 0)
    ]

    private var symbolBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(ContentView.symbolKeys.indices, id: \.self) { i in
                    let k = ContentView.symbolKeys[i]
                    Button {
                        if k.0 == "⇥" { editor.tab() } else { editor.insert(k.1, back: k.2) }
                    } label: {
                        Text(k.0)
                            .font(MonoFont.font(14))
                            .foregroundStyle(VS.fg)
                            .frame(minWidth: 34, minHeight: 26)
                            .background(VS.input, in: RoundedRectangle(cornerRadius: 3))
                            .overlay(RoundedRectangle(cornerRadius: 3).stroke(VS.inputBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
        }
        .background(VS.tabsBar)
        .overlay(alignment: .top) { VS.border.frame(height: 1) }
    }

    // MARK: Panel (PROBLEMS · TERMINAL)

    var panelView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(PanelTab.allCases, id: \.self) { t in
                            PanelTabLabel(title: t.title, active: panelTab == t,
                                          badge: t == .problems && py.errorLine != nil ? "1" : nil) { panelTab = t }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                panelActions
                    .fixedSize()
            }
            .padding(.leading, 8).padding(.trailing, 8)
            .frame(height: VS.titleBarHeight)
            panelContent
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(VS.panel)
        .overlay(alignment: .top) { if !VS.modern { VS.border.frame(height: 1) } }
    }

    @ViewBuilder private var panelActions: some View {
        HStack(spacing: 4) {
            switch panelTab {
            case .terminal:
                HStack(spacing: 4) {
                    Codicon(.terminal, size: 14, color: VS.fg)
                    Text(terminalTitle).font(.system(size: 12)).foregroundStyle(VS.fg)
                    Circle().fill(py.ready ? Color(hex: 0x89D185) : Color(hex: 0xCCA700)).frame(width: 6, height: 6)
                }
                .padding(.horizontal, 6)
                .help(py.ready ? "Python \(PythonStore.shared.active.python) ready" : "Loading Python…")
                if py.running {
                    ActionButton(icon: .debugStop, help: "Kill Terminal Process (⌘.)", color: VS.debugRed) { py.stop() }
                }
                ActionButton(icon: .trash, help: "Clear Terminal (⌘K)") { py.clear() }
            case .output:
                HStack(spacing: 4) {
                    Codicon(.output, size: 14, color: VS.fg)
                    Text("Python").font(.system(size: 12)).foregroundStyle(VS.fg)
                }
                .padding(.horizontal, 6)
                ActionButton(icon: .clearAll, help: "Clear Output") { py.clearOutput() }
            case .debugConsole:
                ActionButton(icon: .clearAll, help: "Clear Console") { py.console.lines.removeAll() }
            case .problems, .ports:
                EmptyView()
            }
            Rectangle().fill(VS.border).frame(width: 1, height: 16).padding(.horizontal, 2)
            ActionButton(icon: panelMaximized ? .chevronDown : .chevronUp,
                         help: panelMaximized ? "Restore Panel Size" : "Maximize Panel Size") {
                withAnimation(.easeInOut(duration: 0.15)) { panelMaximized.toggle() }
            }
            ActionButton(icon: .close, help: "Hide Panel (⌘J)") {
                withAnimation(.easeInOut(duration: 0.15)) { showPanel = false }
            }
        }
    }
    
    @ViewBuilder private var panelContent: some View {
        let _ = LaunchGuard.mark("drawing: panel")
        switch panelTab {
        case .terminal:
            TerminalOutputView(term: py.term,
                               fontSize: CGFloat(max(11, settings.editorFontSize - 1)),
                               fileName: Workspace.displayName(errorSourceFile ?? "main.py"),
                               sourceLine: { n in sourceLine(n) },
                               onGoToLine: { line in goTo(line: line, in: errorSourceFile) },
                               prompt: activePrompt,
                               running: py.running || remote.running,
                               sessionOpen: py.replActive,
                               onCommand: { c in terminalCommand(c) })
        case .output:
            OutputPanel(term: py.term, fontSize: CGFloat(max(11, settings.editorFontSize - 2)))
        case .debugConsole:
            DebugConsolePanel(console: py.console, paused: py.debug != nil,
                              fontSize: CGFloat(max(11, settings.editorFontSize - 1))) { e in py.debugEval(e) }
        case .ports:
            PortsPanel()
        case .problems:
            problemsView
        }
    }
    
    // The file the last run / error belongs to (for the traceback in the terminal)
    private var errorSourceFile: String? { py.errorFile ?? ws.activeName }
    
    private func sourceLine(_ n: Int) -> String? {
        guard let f = errorSourceFile else { return nil }
        let lines = ws.content(of: f).components(separatedBy: "\n")
        return n >= 1 && n <= lines.count ? lines[n - 1] : nil
    }
    
    private var problemsView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let line = py.errorLine {
                    let file = py.errorFile ?? ws.activeName ?? ""
                    HStack(spacing: 6) {
                        Codicon(.chevronDown, size: 16, color: VS.fg)
                        FileIcon(path: file)
                        Text(Workspace.displayName(file)).font(.system(size: 13)).foregroundStyle(VS.fg)
                        Text(Workspace.parent(file)).font(.system(size: 12)).foregroundStyle(VS.descFg)
                        Text("1")
                            .font(.system(size: 11))
                            .foregroundStyle(Color(hex: 0xF8F8F8))
                            .padding(.horizontal, 6)
                            .background(Color(hex: 0x616161), in: Capsule())
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, 12)
                    .frame(height: VS.rowHeight)
                    HStack(spacing: 6) {
                        Codicon(.error, size: 16, color: VS.errorFg)
                        Text(py.errorMessage ?? "Error").font(.system(size: 13)).foregroundStyle(VS.fg).lineLimit(1)
                        Text("Python  [Ln \(line), Col 1]").font(.system(size: 12)).foregroundStyle(VS.descFg)
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, 12 + 22)
                    .frame(height: VS.rowHeight)
                    .contentShape(Rectangle())
                    .listRow(selected: false)
                    .onTapGesture { goToError() }
                }
                lintProblems
                if py.errorLine == nil && lint.errorCount + lint.warningCount == 0 {
                    Text("No problems have been detected in the workspace.")
                        .font(.system(size: 13))
                        .foregroundStyle(VS.fg)
                        .padding(.horizontal, 20).padding(.top, 6)
                }
            }
        }
    }

    // the problems found by the linter, file by file (a tap goes to the line)
    @ViewBuilder private var lintProblems: some View {
        let files = ws.names.filter { !lint.list(ws.fileKey($0)).isEmpty }
        ForEach(files, id: \.self) { file in
            let list = lint.list(ws.fileKey(file))
            HStack(spacing: 6) {
                Codicon(.chevronDown, size: 16, color: VS.fg)
                FileIcon(path: file)
                Text(Workspace.displayName(file)).font(.system(size: 13)).foregroundStyle(VS.fg)
                Text(Workspace.parent(file)).font(.system(size: 12)).foregroundStyle(VS.descFg)
                Text("\(list.count)")
                    .font(.system(size: 11)).foregroundStyle(Color(hex: 0xF8F8F8))
                    .padding(.horizontal, 6)
                    .background(Color(hex: 0x616161), in: Capsule())
                Spacer(minLength: 0)
            }
            .padding(.leading, 12)
            .frame(height: VS.rowHeight)
            ForEach(list) { i in
                HStack(spacing: 6) {
                    Codicon(i.error ? .error : .warning, size: 16, color: i.error ? VS.errorFg : Color(hex: 0xCCA700))
                    Text(i.message).font(.system(size: 13)).foregroundStyle(VS.fg).lineLimit(1)
                    Text("Python  [Ln \(i.line), Col \(i.col)]").font(.system(size: 12)).foregroundStyle(VS.descFg)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 12 + 22)
                .frame(height: VS.rowHeight)
                .contentShape(Rectangle())
                .listRow(selected: false)
                .onTapGesture { goTo(line: i.line, in: file) }
            }
        }
    }

    // MARK: Secondary side bar: the Live Preview, or the PDF of the open file

    // the secondary side bar is open: Chat, Live Preview or PDF
    var secondaryOpen: Bool { showChat || showLocalAI || showPreview || (showPDF && settings.pdfEnabled) }

    @ViewBuilder var secondarySideBar: some View {
        if showLocalAI {
            LocalAIPanel(store: localAI) { toggleLocalAI() }
                .overlay(alignment: .leading) { if !VS.modern { VS.border.frame(width: 1) } }
        } else if showChat {
            ChatPanel(store: chat, ws: ws) { toggleChat() }
                .overlay(alignment: .leading) { if !VS.modern { VS.border.frame(width: 1) } }
        } else if showPreview {
            LivePreviewPanel(onClose: { closeLivePreview() })
                .overlay(alignment: .leading) { if !VS.modern { VS.border.frame(width: 1) } }
        } else {
            pdfSideBar
        }
    }

    // The page to show: the open HTML file, otherwise the one already shown, otherwise an index.html
    // next to the open file or at the top of the folder
    func livePreviewTarget() -> String? {
        if let n = ws.activeName, SyntaxLanguage.of(n) == .html { return n }
        if let p = LivePreview.shared.path, ws.previewData(p) != nil { return p }
        var candidates: [String] = []
        if let n = ws.activeName { candidates.append(Workspace.join(Workspace.parent(n), "index.html")) }
        candidates.append("index.html")
        return candidates.first { ws.previewData($0) != nil }
    }

    // Live Preview: Show Preview (also "Go Live" in the status bar)
    func showLivePreview() {
        let p = LivePreview.shared
        let runner = py
        p.onConsole = { [weak runner] text, error in runner?.log(text, error ? .err : .out, output: true) }
        if let t = livePreviewTarget() { p.open(t, in: ws) }
        withAnimation(.easeInOut(duration: 0.15)) {
            showPDF = false
            showChat = false
            showLocalAI = false
            showPreview = true
        }
    }

    // View › Chat (⌃⌘I), the ✦ of the title bar
    func toggleChat() {
        withAnimation(.easeInOut(duration: 0.15)) {
            if showChat {
                showChat = false
            } else {
                showPreview = false
                showPDF = false
                showLocalAI = false
                showChat = true
            }
        }
    }

    // the local AI (the sparkle between Claude and the moon)
    func toggleLocalAI() {
        withAnimation(.easeInOut(duration: 0.15)) {
            if showLocalAI {
                showLocalAI = false
            } else {
                showPreview = false
                showPDF = false
                showChat = false
                showLocalAI = true
            }
        }
    }

    // run_file of Claude: runs the file like the Run button and gives back what the terminal printed
    func runForChat(_ path: String, _ done: @escaping (String) -> Void) {
        guard ws.names.contains(path), Workspace.isRunnable(path) else {
            done("Can't run \(path): only .py, .js and .sql files of the folder can be run.")
            return
        }
        guard py.ready, !py.running, py.cellBusy == nil else {
            done("Python is busy or still loading: try again in a moment.")
            return
        }
        let runner = py
        let lastID = runner.term.lines.last?.id
        let once = OnceFlag()
        let box = ObserverBox()
        func collect() -> String {
            let lines = runner.term.lines
            let start = lastID.flatMap { id in lines.firstIndex { $0.id == id } }.map { $0 + 1 } ?? 0
            return lines[min(start, lines.count)...].filter { !$0.output && $0.kind != .cmd }
                .map { $0.kind == .err ? Traceback.plain($0.text, file: path) : $0.text }
                .joined(separator: "\n")
        }
        box.token = NotificationCenter.default.addObserver(forName: .programFinished, object: nil, queue: .main) { _ in
            box.remove()
            // the last lines of the terminal arrive a moment later
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                if once.take() { done(collect()) }
            }
        }
        // a program that waits for input() or loops forever is stopped after a minute
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) {
            if once.take() {
                box.remove()
                runner.stop()
                done(collect() + "\n(stopped after 60 seconds: the program was still running or waiting for input)")
            }
        }
        activate(path)
        runFile(path)
    }

    func closeLivePreview() {
        LivePreview.shared.close()
        withAnimation(.easeInOut(duration: 0.15)) { showPreview = false }
    }

    func isWebFile(_ n: String) -> Bool {
        [.html, .css, .javascript].contains(SyntaxLanguage.of(n))
    }

    var pdfSideBar: some View {
        PDFPanel(fileKey: ws.activeName.map { ws.fileKey($0) },
                 fileName: ws.activeName.map { Workspace.displayName($0) } ?? "",
                 onPick: {
            pdfTarget = ws.activeName
            sheet = .pdf
        },
                 onClose: { withAnimation(.easeInOut(duration: 0.15)) { showPDF = false } })
        .overlay(alignment: .leading) { if !VS.modern { VS.border.frame(width: 1) } }
    }
}

// folder › file.py › function — follows the cursor (observes only the cursor position)
struct Breadcrumbs: View {
    let folder: String
    let path: String
    @ObservedObject var cursor: CursorStatus
    let content: () -> String
    // only the line matters here: moving along a line doesn't redraw the breadcrumbs
    @State private var line = 1
    
    var body: some View {
        let parts = path.split(separator: "/").map(String.init)
        let symbol = enclosingSymbol()
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                Text(folder).padding(.trailing, 2)
                ForEach(Array(parts.enumerated()), id: \.offset) { pair in
                    Codicon(.chevronRight, size: 14, color: VS.fg.opacity(0.8))
                    if pair.offset == parts.count - 1 {
                        FileIcon(path: path, size: 14).padding(.trailing, 4)
                    }
                    Text(pair.element)
                }
                if let s = symbol {
                    Codicon(.chevronRight, size: 14, color: VS.fg.opacity(0.8))
                    Codicon(s.isClass ? .symbolClass : .symbolMethod, size: 14,
                            color: s.isClass ? Color(hex: 0xEE9D28) : Color(hex: 0xB180D7))
                        .padding(.trailing, 4)
                    Text(s.name)
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(VS.fg.opacity(0.8))
            .padding(.horizontal, 14)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: VS.breadcrumbHeight)
        .background(VS.editor)
        .onAppear { line = cursor.line }
        .onReceive(cursor.$line.removeDuplicates()) { line = $0 }
    }
    
    // The def/class the cursor is in (the last segment of the VS Code breadcrumbs)
    private func enclosingSymbol() -> (name: String, isClass: Bool)? {
        guard Workspace.isPython(path) else { return nil }
        let lines = content().components(separatedBy: "\n")
        guard line >= 1, line - 1 < lines.count else { return nil }
        let first = lines[line - 1]
        // blocks that can contain the cursor are less indented than its line
        var limit = first.trimmingCharacters(in: .whitespaces).isEmpty ? Int.max : first.prefix { $0 == " " }.count
        var i = line - 1
        while i >= 0 {
            let raw = lines[i]
            let t = raw.trimmingCharacters(in: .whitespaces)
            if !t.isEmpty {
                let ind = raw.prefix { $0 == " " }.count
                if i == line - 1 || ind < limit {
                    for (kw, isClass) in [("def ", false), ("async def ", false), ("class ", true)] where t.hasPrefix(kw) {
                        let name = String(t.dropFirst(kw.count).prefix { $0.isLetter || $0.isNumber || $0 == "_" })
                        if !name.isEmpty { return (name, isClass) }
                    }
                    if i != line - 1 {
                        if ind == 0 { return nil }
                        limit = ind
                    }
                }
            }
            i -= 1
        }
        return nil
    }
}

// MARK: - Pieces

struct EditorTab<Icon: View>: View {
    let title: String
    let active: Bool
    let hasError: Bool
    var groupFocused: Bool = true       // the active tab of a group that isn't focused is dimmer, without the blue line
    @ViewBuilder let icon: () -> Icon
    let onSelect: () -> Void
    let onClose: () -> Void
    @State private var hover = false
    @State private var closeHover = false

    var body: some View {
        HStack(spacing: 6) {
            icon()
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(hasError ? VS.errorFg : titleColor)
                .lineLimit(1)
            Button(action: onClose) {
                Codicon(.close, size: 16, color: active ? VS.tabActiveFg : VS.tabInactiveFg)
                    .frame(width: 20, height: 20)
                    .background(closeHover ? Color(hex: 0x5A5D5E).opacity(0.31) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 5))
            }
            .buttonStyle(.plain)
            .opacity(active || hover ? 1 : 0)
            .onHover { closeHover = $0 }
            .help("Close (⌘W)")
        }
        .padding(.leading, 10).padding(.trailing, 6)
        .frame(minWidth: 80)
        .frame(height: VS.tabHeight)
        .background(tabShape.fill(active ? VS.tabActive : (hover ? VS.tabActive : VS.tabInactive)))
        .overlay(alignment: .top) { if active && groupFocused && !VS.modern { VS.accent.frame(height: 1) } }
        .overlay(alignment: .bottom) { if !active { VS.border.frame(height: 1) } }
        .overlay(alignment: .trailing) { if !VS.modern { VS.border.frame(width: 1) } }
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .onHover { hover = $0 }
    }
}

// tab.unfocusedActiveForeground is the active color at half opacity
private extension EditorTab {
    // modern UI: tabs with rounded top corners and no separators
    var tabShape: UnevenRoundedRectangle {
        let r: CGFloat = VS.modern ? 6 : 0
        return UnevenRoundedRectangle(topLeadingRadius: r, bottomLeadingRadius: 0,
                                      bottomTrailingRadius: 0, topTrailingRadius: r, style: .continuous)
    }
    
    var titleColor: Color {
        if !active { return VS.tabInactiveFg }
        return groupFocused ? VS.tabActiveFg : VS.tabActiveFg.opacity(0.5)
    }
}

// A tab dragged between editor groups: "group\nfile", recognized by the name of the item
enum EditorTabDrag {
    static let name = "idle-editor-tab"
    
    static func provider(group: Int, name file: String) -> NSItemProvider {
        let p = NSItemProvider(object: "\(group)\n\(file)" as NSString)
        p.suggestedName = name
        return p
    }
    
    static func parse(_ s: String) -> (group: Int, name: String)? {
        let parts = s.split(separator: "\n", maxSplits: 1).map(String.init)
        guard parts.count == 2, let g = Int(parts[0]) else { return nil }
        return (g, parts[1])
    }
}

struct PanelTabLabel: View {
    let title: String
    let active: Bool
    let badge: String?
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 11))
                    .foregroundStyle(active || hover ? Color(hex: 0xE7E7E7) : Color(hex: 0x9D9D9D))
                if let b = badge {
                    Text(b)
                        .font(.system(size: 11))
                        .foregroundStyle(Color(hex: 0xF8F8F8))
                        .padding(.horizontal, 5)
                        .frame(minWidth: 18, minHeight: 18)
                        .background(Color(hex: 0x616161), in: Capsule())
                }
            }
            .padding(.vertical, 6)
            .overlay(alignment: .bottom) {
                if active && !VS.modern { VS.accent.frame(height: 1).offset(y: 2) }
            }
            .padding(.horizontal, VS.modern ? 8 : 10)
            // modern UI: the active tab is a rounded pill
            .background {
                if VS.modern && (active || hover) {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(active ? Color(hex: 0x2C2D2E) : VS.listHover)
                        .frame(height: 24)
                }
            }
            .padding(.horizontal, VS.modern ? 2 : 0)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct KeyCap: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(VS.fg.opacity(0.8))
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(Color(hex: 0x808080).opacity(0.17), in: RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color(hex: 0x333333).opacity(0.6), lineWidth: 1))
            .overlay(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 3).fill(Color(hex: 0x444444).opacity(0.6)).frame(height: 1)
            }
    }
}

// The floating debug toolbar of VS Code (top center of the editor)
struct DebugToolbar: View {
    let paused: Bool
    var canStepBack = false              // time travel: there are recorded steps before this one
    let send: (String) -> Void

    var body: some View {
        HStack(spacing: 2) {
            // the drag handle (2 × 3 dots)
            VStack(spacing: 2) {
                ForEach(0..<3, id: \.self) { _ in
                    HStack(spacing: 2) {
                        Circle().frame(width: 2, height: 2)
                        Circle().frame(width: 2, height: 2)
                    }
                }
            }
            .foregroundStyle(VS.fg.opacity(0.4))
            .frame(width: 12, height: 26)
            ActionButton(icon: paused ? .debugContinue : .debugPause, help: paused ? "Continue (F5)" : "Running…",
                         color: VS.debugBlue, enabled: paused) { send("continue") }
            ActionButton(icon: .debugStepOver, help: "Step Over (F10)", color: VS.debugBlue, enabled: paused) { send("over") }
            ActionButton(icon: .debugStepInto, help: "Step Into (F11)", color: VS.debugBlue, enabled: paused) { send("into") }
            ActionButton(icon: .debugStepOut, help: "Step Out (⇧F11)", color: VS.debugBlue, enabled: paused) { send("out") }
            // the buttons VS Code shows when the debugger supports going back (supportsStepBack)
            ActionButton(icon: .debugStepBack, help: "Step Back", color: VS.debugBlue,
                         enabled: paused && canStepBack) { send("back") }
            ActionButton(icon: .debugReverseContinue, help: "Reverse", color: VS.debugBlue,
                         enabled: paused && canStepBack) { send("rcontinue") }
            ActionButton(icon: .debugRestart, help: "Restart (⇧⌘F5)", color: VS.debugGreen) { send("restart") }
            ActionButton(icon: .debugStop, help: "Stop (⇧F5)", color: VS.debugRed) { send("stop") }
        }
        .padding(.horizontal, 4).padding(.vertical, 2)
        .background(Color(hex: 0x181818), in: RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(VS.widgetBorder.opacity(0.6), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.36), radius: 8, y: 2)
    }
}
