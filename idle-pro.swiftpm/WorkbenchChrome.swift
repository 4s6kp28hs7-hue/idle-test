import SwiftUI
import UIKit

// MARK: - Title bar, activity bar, status bar

extension ContentView {

    // MARK: Title bar (menu bar · command center · layout controls), 35 pt like VS Code

    func titleBar(_ w: CGFloat) -> some View {
        LaunchGuard.mark("drawing: title bar")
        let full = w >= 820
        let right: CGFloat = 5 * 26 + 12
        let left = (full ? menuBarWidth : 34) + 8
        let side = max(left, right)
        // centered in the window, with the arrows (52 pt) at its left and 8 pt of air on each side
        let cc = min(600, w - 2 * side - 2 * 52 - 16)
        return ZStack {
            HStack(spacing: 0) {
                if full { menuBar } else { compactMenu }
                Spacer(minLength: 0)
                layoutControls
                    .padding(.trailing, 8)
            }
            if cc >= 140 {
                HStack(spacing: 4) {
                    ActionButton(icon: .arrowLeft, help: "Go Back (⌃-)", enabled: canGoBack) { navigate(-1) }
                    ActionButton(icon: .arrowRight, help: "Go Forward (⌃⇧-)", enabled: canGoForward) { navigate(1) }
                    commandCenter.frame(width: cc)
                    // the integrated browser (like the globe of VS Code next to the command center)
                    if LaunchOptions.current.browser {
                    ActionButton(icon: .globe, help: browserIsOpen ? "Browser Tabs (⇧⌘A)" : "Open Integrated Browser (⌥⌘/)",
                                 active: activeSpecial == .browser) { openBrowser() }
                    }
                }
                .offset(x: -13)
            }
        }
        .frame(height: VS.titleBarHeight)
        .background(VS.titleBar)
        .overlay(alignment: .bottom) { if !VS.modern { VS.border.frame(height: 1) } }
    }

    static let menuTitles = ["File", "Edit", "Selection", "View", "Go", "Run", "Terminal", "Help"]

    // the small icon of the app before the menus (like VS Code): About
    private var appIconButton: some View {
        Button { about.shown = true } label: {
            Image("AboutIcon")
                .resizable()
                .interpolation(.high)
                .frame(width: 16, height: 16)
                .clipShape(RoundedRectangle(cornerRadius: 3.6, style: .continuous))
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("About Idle Pro")
    }

    private var menuBar: some View {
        HStack(spacing: 0) {
            appIconButton
            ForEach(ContentView.menuTitles, id: \.self) { t in
                MenuButton(id: "menubar.\(t)", menuBar: true, items: { menuItems(t) }) { open in
                    MenuBarTitle(title: t, open: open)
                }
            }
        }
        .padding(.leading, 4)
        .fixedSize()
        .onGeometryChange(for: CGFloat.self, of: { proxy in proxy.size.width },
                          action: { newValue in menuBarWidth = newValue })
    }

    // Narrow windows: the "☰" button of VS Code, with the menus as a list
    private var compactMenu: some View {
        MenuButton(id: "menubar.compact", items: {
            ContentView.menuTitles.map { t in
                VSMenuItem.item(t) {
                    menus.show(menuItems(t), anchor: CGRect(x: 4, y: 4, width: 30, height: 28),
                               source: "menubar.\(t)")
                }
            }
        }) { open in
            Codicon(.menu, size: 16)
                .frame(width: 30, height: 26)
                .background(open ? Color.white.opacity(0.1) : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                .padding(.leading, 4)
        }
    }

    private var commandCenter: some View {
        CommandCenterBox(title: ws.folderTitle) { ExtraCommand.quickOpen.send() }
    }

    private var layoutControls: some View {
        HStack(spacing: 4) {
            // Claude: the Chat in the secondary side bar
            if LaunchOptions.current.claudeButton {
                ClaudeTitleButton(active: showChat) { toggleChat() }
            }
            // the local AI (Apple Intelligence)
            LocalAITitleButton(active: showLocalAI) { toggleLocalAI() }
            // Focus (like iOS): its icon, and the list of your Focus under it
            if LaunchOptions.current.focus {
                FocusTitleButton(open: showFocusMenu) {
                    withAnimation(.easeOut(duration: 0.12)) { showFocusMenu.toggle() }
                }
            }
            ActionButton(icon: showSidebar ? .layoutSidebarLeft : .layoutSidebarLeftOff,
                         help: "Toggle Primary Side Bar (⌘B)") { toggleSidebar() }
            ActionButton(icon: showPanel ? .layoutPanel : .layoutPanelOff,
                         help: "Toggle Panel (⌘J)") { togglePanel(panelTab) }
            if settings.pdfEnabled {
                ActionButton(icon: showPDF ? .layoutSidebarRight : .layoutSidebarRightOff,
                             help: "Toggle Secondary Side Bar · PDF (⌥⌘B)") {
                    withAnimation(.easeInOut(duration: 0.15)) { showChat = false; showLocalAI = false; showPDF.toggle() }
                }
            }
        }
    }

    // MARK: Menus of the menu bar

    // One function per menu, and one append per item: long array literals of closures
    // are too much for the type checker of Swift Playgrounds
    func menuItems(_ title: String) -> [VSMenuItem] {
        switch title {
        case "File": return fileMenu()
        case "Edit": return editMenu()
        case "Selection": return selectionMenu()
        case "View": return viewMenu()
        case "Go": return goMenu()
        case "Run": return runMenuItems()
        case "Terminal": return terminalMenu()
        default: return helpMenu()
        }
    }
    
    private var hasFileOpen: Bool { ws.activeName != nil && activeSpecial == nil }
    
    private func fileMenu() -> [VSMenuItem] {
        let hasFile = hasFileOpen
        var m: [VSMenuItem] = []
        m.append(VSMenuItem.item("New File…", "⌘N") { perform(.newFile) })
        m.append(VSMenuItem.item("New Jupyter Notebook") { ws.newNotebook() })
        m.append(VSMenuItem.item("New Folder…", "⌥⌘N") { perform(.newFolder) })
        m.append(VSMenuItem.item("New Window", "⇧⌘N") { newWindow() })
        m.append(VSMenuItem.separator)
        m.append(VSMenuItem.item("Open Folder…", "⇧⌘O") { sheet = .folder })
        if ws.isExternal {
            m.append(VSMenuItem.item("Use Local Folder") { ws.useLocal() })
        }
        m.append(VSMenuItem.separator)
        m.append(VSMenuItem.item("Save", "⌘S", enabled: hasFile) { ws.flush() })
        m.append(VSMenuItem.item("Share…", enabled: hasFile) { shareFile() })
        m.append(VSMenuItem.separator)
        m.append(VSMenuItem.item("Preferences: Settings", "⌘,") { openSpecial(.settings) })
        m.append(VSMenuItem.separator)
        let canClose = ws.activeName != nil || activeSpecial != nil
        m.append(VSMenuItem.item("Close Editor", "⌘W", enabled: canClose) { closeActiveEditor() })
        m.append(VSMenuItem.item("Close All Editors") { closeAllEditors() })
        m.append(VSMenuItem.separator)
        m.append(VSMenuItem.item("Switch Window…", "⌃W") { ExtraCommand.switchWindow.send() })
        m.append(VSMenuItem.item("Close Window", "⇧⌘W") { closeWindow() })
        return m
    }
    
    // every group closes, the editor goes back to a single group
    private func closeAllEditors() {
        specials = []
        activeSpecial = nil
        groups = [EditorGroupState()]
        focusedGroup = 0
        editorLayout = .single
        ws.openNames.forEach { ws.close($0) }
    }
    
    private func editMenu() -> [VSMenuItem] {
        let hasFile = hasFileOpen
        let canUndo = hasFile && editor.canUndo
        let canRedo = hasFile && editor.canRedo
        var m: [VSMenuItem] = []
        m.append(VSMenuItem.item("Undo", "⌘Z", enabled: canUndo) { editor.undo() })
        m.append(VSMenuItem.item("Redo", "⇧⌘Z", enabled: canRedo) { editor.redo() })
        m.append(VSMenuItem.separator)
        m.append(VSMenuItem.item("Cut", "⌘X", enabled: hasFile) {
            editorAction(#selector(UIResponderStandardEditActions.cut(_:)))
        })
        m.append(VSMenuItem.item("Copy", "⌘C", enabled: hasFile) {
            editorAction(#selector(UIResponderStandardEditActions.copy(_:)))
        })
        m.append(VSMenuItem.item("Paste", "⌘V", enabled: hasFile) {
            editorAction(#selector(UIResponderStandardEditActions.paste(_:)))
        })
        m.append(VSMenuItem.separator)
        m.append(VSMenuItem.item("Find", "⌘F", enabled: hasFile) { presentFind(replace: false) })
        m.append(VSMenuItem.item("Replace", "⌥⌘F", enabled: hasFile) { presentFind(replace: true) })
        m.append(VSMenuItem.separator)
        m.append(VSMenuItem.item("Find in Files", "⇧⌘F") { showSearchView() })
        m.append(VSMenuItem.separator)
        m.append(VSMenuItem.item("Toggle Line Comment", "⌘/", enabled: hasFile) { editor.toggleComment() })
        return m
    }
    
    private func showSearchView() {
        sideView = .search
        withAnimation { showSidebar = true }
    }
    
    private func selectionMenu() -> [VSMenuItem] {
        let hasFile = hasFileOpen
        var m: [VSMenuItem] = []
        m.append(VSMenuItem.item("Select All", "⌘A", enabled: hasFile) {
            editorAction(#selector(UIResponderStandardEditActions.selectAll(_:)))
        })
        m.append(VSMenuItem.separator)
        m.append(VSMenuItem.item("Indent Line", "⌘]", enabled: hasFile) { editor.indent() })
        m.append(VSMenuItem.item("Outdent Line", "⌘[", enabled: hasFile) { editor.outdent() })
        m.append(VSMenuItem.item("Toggle Line Comment", "⌘/", enabled: hasFile) { editor.toggleComment() })
        // the same as VS Code's Selection menu (also by touch, where the shortcuts don't arrive)
        let ctv = editor.textView as? CodeTextView
        let on = hasFile && ctv != nil
        m.append(VSMenuItem.separator)
        m.append(VSMenuItem.item("Copy Line Up", "⇧⌥↑", enabled: on) { ctv?.duplicateLines(down: false) })
        m.append(VSMenuItem.item("Copy Line Down", "⇧⌥↓", enabled: on) { ctv?.duplicateLines(down: true) })
        m.append(VSMenuItem.item("Move Line Up", "⌥↑", enabled: on) { ctv?.moveLines(down: false) })
        m.append(VSMenuItem.item("Move Line Down", "⌥↓", enabled: on) { ctv?.moveLines(down: true) })
        m.append(VSMenuItem.separator)
        m.append(VSMenuItem.item("Add Cursor Above", "⌥⌘↑", enabled: on) { ctv?.addCursorVertically(down: false) })
        m.append(VSMenuItem.item("Add Cursor Below", "⌥⌘↓", enabled: on) { ctv?.addCursorVertically(down: true) })
        m.append(VSMenuItem.item("Add Next Occurrence", "⌘D", enabled: on) { ctv?.addNextOccurrence() })
        m.append(VSMenuItem.item("Select All Occurrences", "⇧⌘L", enabled: on) { ctv?.selectAllOccurrences() })
        m.append(VSMenuItem.separator)
        m.append(VSMenuItem.item("Column Selection Mode", checked: editor.columnMode) { editor.columnMode.toggle() })
        return m
    }
    
    private func viewMenu() -> [VSMenuItem] {
        let explorerOn = showSidebar && sideView == .explorer
        let searchOn = showSidebar && sideView == .search
        let debugOn = showSidebar && sideView == .debug
        let problemsOn = showPanel && panelTab == .problems
        let outputOn = showPanel && panelTab == .output
        let consoleOn = showPanel && panelTab == .debugConsole
        let terminalOn = showPanel && panelTab == .terminal
        var m: [VSMenuItem] = []
        m.append(VSMenuItem.item("Command Palette…", "⇧⌘P") { ExtraCommand.commandPalette.send() })
        m.append(VSMenuItem.separator)
        m.append(VSMenuItem.item("Explorer", "⇧⌘E", checked: explorerOn) { showView(.explorer) })
        m.append(VSMenuItem.item("Search", "⇧⌘F", checked: searchOn) { showView(.search) })
        m.append(VSMenuItem.item("Source Control", "⌃⇧G", checked: showSidebar && sideView == .scm) { showView(.scm) })
        m.append(VSMenuItem.item("Extensions", "⇧⌘X", checked: showSidebar && sideView == .extensions) { showView(.extensions) })
        m.append(VSMenuItem.item("Aula live", checked: showSidebar && sideView == .liveShare) { showView(.liveShare) })
        m.append(VSMenuItem.item("Chat", "⌃⌘I", checked: showChat) { toggleChat() })
        m.append(VSMenuItem.item("Browser", "⌥⌘/", checked: activeSpecial == .browser) { openBrowser() })
        m.append(VSMenuItem.item("Run", "⇧⌘D", checked: debugOn) { showView(.debug) })
        m.append(VSMenuItem.separator)
        m.append(VSMenuItem.item("Problems", "⇧⌘M", checked: problemsOn) { togglePanel(.problems) })
        m.append(VSMenuItem.item("Output", checked: outputOn) { togglePanel(.output) })
        m.append(VSMenuItem.item("Debug Console", checked: consoleOn) { togglePanel(.debugConsole) })
        m.append(VSMenuItem.item("Terminal", "⌘J", checked: terminalOn) { togglePanel(.terminal) })
        m.append(VSMenuItem.separator)
        m.append(VSMenuItem.item("Primary Side Bar", "⌘B", checked: showSidebar) { toggleSidebar() })
        m.append(VSMenuItem.item("Panel", "⌘J", checked: showPanel) { togglePanel(panelTab) })
        m.append(VSMenuItem.item("Maximized Panel", checked: panelMaximized) { toggleMaximizedPanel() })
        if settings.pdfEnabled {
            m.append(VSMenuItem.item("Secondary Side Bar (PDF)", "⌥⌘B", checked: showPDF) { perform(.togglePDF) })
        }
        m.append(VSMenuItem.item("Live Preview", checked: showPreview) {
            if showPreview { closeLivePreview() } else { showLivePreview() }
        })
        m.append(VSMenuItem.item("Symbol Bar (touch)", "⌥⌘S", checked: showSymbols) { perform(.toggleSymbols) })
        let st = SettingsStore.shared
        m.append(VSMenuItem.item("Minimap", checked: st.minimap) { st.minimap.toggle() })
        m.append(VSMenuItem.item("Sticky Scroll", checked: st.stickyScroll) { st.stickyScroll.toggle() })
        m.append(VSMenuItem.item("Bracket Pair Colorization", checked: st.bracketColors) { st.bracketColors.toggle() })
        m.append(VSMenuItem.separator)
        appendLayoutItems(&m)
        m.append(VSMenuItem.separator)
        m.append(VSMenuItem.item("Zoom In", "⌘+") { settings.changeFont(1) })
        m.append(VSMenuItem.item("Zoom Out", "⌘-") { settings.changeFont(-1) })
        m.append(VSMenuItem.item("Reset Zoom", "⌘0") { settings.resetFont() })
        m.append(VSMenuItem.separator)
        let autocomplete = settings.autocompleteEnabled
        m.append(VSMenuItem.item("Autocomplete", "⌥⌘A", checked: autocomplete) { toggleAutocomplete() })
        return m
    }
    
    // View › Editor Layout (a flat list: the menus of Idle have no submenus)
    private func appendLayoutItems(_ m: inout [VSMenuItem]) {
        let canSplit = groups.count < 3 || (editorLayout == .twoRows && groups.count < 4)
        m.append(VSMenuItem.item("Split Editor", "⌘\\", enabled: canSplit) { splitEditor() })
        for l in EditorLayout.allCases {
            let on = editorLayout == l
            m.append(VSMenuItem.item("Editor Layout: \(l.title)", checked: on) { setLayout(l) })
        }
        if groups.count > 1 {
            m.append(VSMenuItem.item("Close Editor Group") { closeGroup(focusedGroup) })
        }
    }
    
    private func toggleMaximizedPanel() {
        panelMaximized.toggle()
        if panelMaximized { showPanel = true }
    }
    
    private func toggleAutocomplete() {
        settings.autocompleteEnabled.toggle()
    }
    
    private func goMenu() -> [VSMenuItem] {
        let hasFile = hasFileOpen
        let several = ws.openNames.count > 1
        let hasError = py.errorLine != nil
        var m: [VSMenuItem] = []
        m.append(VSMenuItem.item("Back", "⌃-", enabled: canGoBack) { navigate(-1) })
        m.append(VSMenuItem.item("Forward", "⌃⇧-", enabled: canGoForward) { navigate(1) })
        m.append(VSMenuItem.separator)
        m.append(VSMenuItem.item("Go to File…", "⌘P") { ExtraCommand.quickOpen.send() })
        m.append(VSMenuItem.item("Go to Line…", "⌃G", enabled: hasFile) { ExtraCommand.goToLine.send() })
        m.append(VSMenuItem.separator)
        m.append(VSMenuItem.item("Next Editor", "⇧⌘]", enabled: several) { cycleTab(1) })
        m.append(VSMenuItem.item("Previous Editor", "⇧⌘[", enabled: several) { cycleTab(-1) })
        m.append(VSMenuItem.separator)
        m.append(VSMenuItem.item("Go to Problem", "⌥⌘E", enabled: hasError) { goToError() })
        return m
    }
    
    private func runMenuItems() -> [VSMenuItem] {
        let hasFile = hasFileOpen
        let paused = py.debug != nil
        let canRun = canRunActive
        let running = py.running
        let hasBreakpoints = !ws.breakpoints.isEmpty
        var m: [VSMenuItem] = []
        m.append(VSMenuItem.item(paused ? "Continue" : "Start Debugging", "F5", enabled: paused || canDebugActive) {
            perform(.debug)
        })
        m.append(VSMenuItem.item("Run Without Debugging", "⌃F5", enabled: canRun) { runTapped() })
        m.append(VSMenuItem.item("Stop", "⇧F5", enabled: running) { py.stop() })
        m.append(VSMenuItem.separator)
        m.append(VSMenuItem.item("Step Over", "F10", enabled: paused) { py.debugCommand("over") })
        m.append(VSMenuItem.item("Step Into", "F11", enabled: paused) { py.debugCommand("into") })
        m.append(VSMenuItem.item("Step Out", "⇧F11", enabled: paused) { py.debugCommand("out") })
        m.append(VSMenuItem.item("Continue", "⌃⌘Y", enabled: paused) { py.debugCommand("continue") })
        let back = py.debug?.canStepBack ?? false
        m.append(VSMenuItem.item("Step Back", enabled: paused && back) { py.debugCommand("back") })
        m.append(VSMenuItem.item("Reverse Continue", enabled: paused && back) { py.debugCommand("rcontinue") })
        m.append(VSMenuItem.separator)
        m.append(VSMenuItem.item("Toggle Breakpoint", "F9", enabled: hasFile) { toggleBreakpointAtCursor() })
        m.append(VSMenuItem.item("Remove All Breakpoints", enabled: hasBreakpoints) { ws.breakpoints = [:] })
        if settings.vizEnabled {
            m.append(VSMenuItem.separator)
            m.append(VSMenuItem.item("Visualize Step by Step", "⌥⌘V", enabled: canDebugActive) { visualizeTapped() })
        }
        return m
    }
    
    private func toggleBreakpointAtCursor() {
        if let n = ws.activeName { ws.toggleBreakpoint(n, line: editor.cursor.line) }
    }
    
    private func terminalMenu() -> [VSMenuItem] {
        let canRun = canRunActive
        let running = py.running
        var m: [VSMenuItem] = []
        m.append(VSMenuItem.item("Show Terminal", "⌘J") { showTerminalPanel() })
        m.append(VSMenuItem.item("Run Active File", "⌘R", enabled: canRun) { runTapped() })
        m.append(VSMenuItem.separator)
        m.append(VSMenuItem.item("Clear Terminal", "⌘K") { py.clear() })
        m.append(VSMenuItem.item("Kill Terminal Process", "⌘.", enabled: running) { py.stop() })
        m.append(VSMenuItem.item("Restart Python", enabled: !running) { py.reload() })
        m.append(VSMenuItem.item("Select Interpreter…") { openInterpreterPicker() })
        return m
    }
    
    private func showTerminalPanel() {
        panelTab = .terminal
        withAnimation { showPanel = true }
    }
    
    private func helpMenu() -> [VSMenuItem] {
        var m: [VSMenuItem] = []
        m.append(VSMenuItem.item("Show All Commands", "⇧⌘P") { ExtraCommand.commandPalette.send() })
        if settings.cheatEnabled {
            m.append(VSMenuItem.item("Python Cheat Sheet", "⌥⌘C") { openSpecial(.cheatSheet) })
        }
        m.append(VSMenuItem.separator)
        m.append(VSMenuItem.item("Accounts…") { openAccount() })
        m.append(VSMenuItem.item("About Idle") { AboutPresenter.shared.shown = true })
        return m
    }
    
    private func editorAction(_ sel: Selector) {
        guard let tv = editor.textView else { return }
        tv.becomeFirstResponder()
        UIApplication.shared.sendAction(sel, to: tv, from: nil, for: nil)
    }

    private func presentFind(replace: Bool) {
        guard let tv = editor.textView else { return }
        tv.becomeFirstResponder()
        tv.findInteraction?.presentFindNavigator(showingReplace: replace)
    }

    // MARK: Activity bar (48 pt)

    var activityBar: some View {
        LaunchGuard.mark("drawing: activity bar")
        let activeBorder: Color = settings.backgroundID == "darkplus" ? Color.white : VS.accent
        return VStack(spacing: 0) {
            ActivityItem(icon: .files, help: "Explorer (⇧⌘E)", active: showSidebar && sideView == .explorer,
                         indicator: activeBorder) { showView(.explorer) }
            ActivityItem(icon: .search, help: "Search (⇧⌘F)", active: showSidebar && sideView == .search,
                         indicator: activeBorder) { showView(.search) }
            ActivityItem(icon: .sourceControl, help: "Source Control (⌃⇧G)", active: showSidebar && sideView == .scm,
                         indicator: activeBorder,
                         badge: git.changes.isEmpty ? nil : "\(git.changes.count)") { showView(.scm) }
            ActivityItem(icon: .debugAlt, help: "Run and Debug (⇧⌘D)", active: showSidebar && sideView == .debug,
                         indicator: activeBorder, badge: py.debug != nil ? "1" : nil) { showView(.debug) }
            ActivityItem(icon: .extensions, help: "Extensions (⇧⌘X)", active: showSidebar && sideView == .extensions,
                         indicator: activeBorder) { showView(.extensions) }
            ActivityItem(icon: .liveShare, help: "Aula live (Live Share)", active: showSidebar && sideView == .liveShare,
                         indicator: activeBorder, badge: live.isActive ? "\(live.participants.count)" : nil) {
                bindLive()
                showView(.liveShare)
            }
            if settings.cheatEnabled {
                ActivityItem(icon: .book, help: "Python Cheat Sheet (⌥⌘C)", active: activeSpecial == .cheatSheet,
                             indicator: Color.clear) { openSpecial(.cheatSheet) }
            }
            Spacer(minLength: 0)
            // the photo (or initials) of the profile; opens Accounts: profiles, sync, statistics
            AccountActivityIcon(lit: showAccount) { openAccount() }
            // the gear opens Settings directly (themes and the rest are inside)
            ActivityIcon(icon: .settingsGear, lit: showSettings)
                .onTapGesture { perform(.settings) }
                .vsContextMenu { manageMenu() }        // long press: the Manage menu (Keyboard Shortcuts, settings.json…)
                .help("Settings (⌘,)")
                .accessibilityLabel("Settings")
                .accessibilityAddTraits(.isButton)
                .padding(.bottom, 4)
        }
        .frame(width: VS.activityBarWidth)
        .frame(maxHeight: .infinity)
        .background(VS.activityBar)
        // in the modern UI the line is there only between the activity bar and the side bar (same card)
        .overlay(alignment: .trailing) {
            if !VS.modern || (showSidebar && !narrow) { VS.border.frame(width: 1) }
        }
    }

    private func accountsMenu() -> [VSMenuItem] {
        [
            VSMenuItem(title: "Idle \(AppInfo.version)", enabled: false),
            VSMenuItem(title: "by \(AppInfo.author)", enabled: false),
            .separator,
            .item("Python \(PythonStore.shared.active.python) (Pyodide)…") { openInterpreterPicker() }
        ]
    }

    private func manageMenu() -> [VSMenuItem] {
        var list: [VSMenuItem] = [
            .item("Command Palette…", "⇧⌘P") { ExtraCommand.commandPalette.send() },
            .separator,
            .item("Settings", "⌘,") { openSpecial(.settings) },
            .item("Keyboard Shortcuts") { openSpecial(.keybindings) },
            .item("Settings (JSON)") { openSpecial(.settingsJSON) }
        ]
        if settings.cheatEnabled { list.append(.item("Python Cheat Sheet", "⌥⌘C") { openSpecial(.cheatSheet) }) }
        list.append(.separator)
        for t in AppBackground.all {
            list.append(.item("Theme: \(t.name)", checked: settings.backgroundID == t.id) { settings.backgroundID = t.id })
        }
        return list
    }

    // MARK: Status bar (22 pt)

    var statusBar: some View {
        LaunchGuard.mark("drawing: status bar")
        let debugging = py.debug != nil || (py.running && py.debugFile != nil)
        let bg: Color = debugging ? VS.statusDebug : VS.statusBar
        let fg: Color = debugging ? Color.white : VS.statusFg
        return HStack(spacing: 0) {
            // remote indicator
            // classic: white on the accent color; modern UI: just the icon on the status bar
            // tap: Remote - SSH (connect to a host, open a remote folder…)
            Button { openRemotePicker() } label: {
                HStack(spacing: 4) {
                    Codicon(.remote, size: 16, color: remote.isConnected || !VS.modern || debugging ? Color.white : fg)
                    if let s = remote.status {
                        Text(s).font(.system(size: 12)).foregroundStyle(Color.white).lineLimit(1)
                    } else if let h = remote.connected {
                        Text("SSH: \(h.host)").font(.system(size: 12)).foregroundStyle(Color.white).lineLimit(1)
                    }
                }
                .padding(.horizontal, remote.isConnected || remote.status != nil ? 8 : 0)
                .frame(minWidth: 34, minHeight: VS.statusBarHeight)
                .background(remote.isConnected || remote.status != nil ? VS.accent : (VS.modern ? Color.clear : VS.accent))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(remote.connected.map { "Editing on \($0.label)" } ?? "Open a Remote Window")
            StatusItem(fg: fg, help: ws.locationLabel) {
                Codicon(ws.isICloud ? .cloud : .folder, size: 14, color: fg)
                Text(ws.folderTitle)
            } action: { sheet = .folder }
            gitStatusItems(fg)
            StatusItem(fg: fg, help: "Problems") {
                Codicon(.error, size: 14, color: fg)
                Text("\((py.errorLine == nil ? 0 : 1) + lint.errorCount)")
                Codicon(.warning, size: 14, color: fg).padding(.leading, 2)
                Text("\(lint.warningCount)")
            } action: { togglePanel(.problems) }
            if py.running {
                StatusItem(fg: fg, help: "") {
                    Codicon(py.debug != nil ? .debugPause : .play, size: 14, color: fg)
                    Text(runningLabel)
                } action: { panelTab = .terminal; showPanel = true }
            }
            Spacer(minLength: 0)
            if activeSpecial == nil, let n = ws.activeName {
                if editor.columnMode {
                    StatusItem(fg: fg, help: "Disable Column Selection Mode") { Text("Column Selection") } action: {
                        editor.columnMode = false
                    }
                }
                CursorStatusItem(fg: fg, cursor: editor.cursor)
                if !narrow {
                    StatusItem(fg: fg, help: "Select Indentation") { Text("Spaces: 4") } action: {}
                    StatusItem(fg: fg, help: "Select Encoding") { Text("UTF-8") } action: {}
                    StatusItem(fg: fg, help: "Select End of Line Sequence") { Text("LF") } action: {}
                }
                StatusItem(fg: fg, help: "Select Language Mode") {
                    Codicon(.code, size: 14, color: fg)
                    Text(languageName(n))
                } action: {}
                // "Go Live" of the Live Server extension: the page next to the editor, updated while typing
                if isWebFile(n) {
                    StatusItem(fg: fg, help: showPreview ? "Close the Live Preview" : "Click to run the Live Preview") {
                        Codicon(.broadcast, size: 14, color: fg)
                        Text(showPreview ? "Live" : "Go Live")
                    } action: { if showPreview { closeLivePreview() } else { showLivePreview() } }
                }
            }
            // Aula live: the people in the session (like the Live Share item of VS Code)
            if live.isActive {
                StatusItem(fg: fg, help: live.role == .host ? "Sharing · code \(live.code)" : "Joined Aula live") {
                    Codicon(.liveShare, size: 14, color: fg)
                    Text("\(live.participants.count)")
                } action: { showView(.liveShare) }
            }
            // the Claude app connector: connected / working
            if LaunchOptions.current.connector {
            BridgeStatusItem(fg: fg) {
                chat.showConnector = true
                if !showChat { toggleChat() }
            }
            }
            // the items of the extensions (Word Count, Pomodoro…)
            ForEach(extensions.statusItems) { it in
                StatusItem(fg: fg, help: it.tooltip) { Text(it.text) } action: {
                    if let c = it.command { extensions.run(command: c) }
                }
            }
            pythonStatus(fg)
            StatusItem(fg: fg, help: notifications.doNotDisturb ? "Do Not Disturb" : "Notifications") {
                Codicon(notifications.doNotDisturb ? .bellSlash : (notifications.unread ? .bellDot : .bell), size: 14, color: fg)
            } action: { notifications.centerOpen.toggle() }
                .padding(.trailing, 6)
        }
        .font(.system(size: 12))
        .frame(height: VS.statusBarHeight)
        .background {
            // the bar, and under it (the edge of the screen) Claude's color while Claude works
            VStack(spacing: 0) {
                bg.frame(height: VS.statusBarHeight)
                ClaudeEdge(base: bg)
            }
            .ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) { VS.border.frame(height: debugging || VS.modern ? 0 : 1) }
    }

    @ViewBuilder private func pythonStatus(_ fg: Color) -> some View {
        if py.loadFailed {
            StatusItem(fg: fg, help: "Python couldn't be loaded: retry, or choose another version") {
                Codicon(.warning, size: 14, color: VS.warningFg)
                Text("Python failed · Retry")
            } action: { py.reload() }
            StatusItem(fg: fg, help: "Select Interpreter") {
                Text("\(PythonStore.shared.active.python) (Pyodide)")
            } action: { openInterpreterPicker() }
        } else if !py.ready {
            StatusItem(fg: fg, help: "Loading Python") {
                ProgressView().controlSize(.mini).tint(fg).scaleEffect(0.7)
                Text("Loading Python…")
            } action: {}
        } else {
            StatusItem(fg: fg, help: "Select Interpreter") {
                Text("\(PythonStore.shared.active.python) (Pyodide)")
            } action: { openInterpreterPicker() }
        }
    }

    private var runningLabel: String {
        if let d = py.debug { return d.replay ? "Paused on line \(d.line) (history)" : "Paused on line \(d.line)" }
        if let f = py.debugFile { return "Debugging \(Workspace.displayName(f))" }
        return "Running"
    }
    
    func languageName(_ path: String) -> String {
        switch Workspace.ext(path) {
        case "py": return "Python"
        case "md": return "Markdown"
        case "json": return "JSON"
        case "csv": return "CSV"
        case "tsv": return "TSV"
        case "html", "htm": return "HTML"
        case "css": return "CSS"
        case "js", "mjs": return "JavaScript"
        case "xml": return "XML"
        case "svg": return "SVG"
        case "sql": return "SQL"
        case "yaml", "yml": return "YAML"
        case "toml": return "TOML"
        case "ini", "cfg": return "Ini"
        case "log": return "Log"
        default: return "Plain Text"
        }
    }
}

// MARK: - Small views of the chrome

struct MenuBarTitle: View {
    let title: String
    let open: Bool
    @State private var hover = false

    var body: some View {
        Text(title)
            .font(.system(size: 13))
            .foregroundStyle(VS.titleFg)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background((open || hover) ? Color.white.opacity(0.1) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 5))
            .onHover { hover = $0 }
    }
}

struct CommandCenterBox: View {
    let title: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Codicon(.search, size: 14, color: VS.titleFg)
                Text(title)
                    .font(.system(size: 12))
                    .foregroundStyle(VS.titleFg)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 22)
            .background(Color.white.opacity(hover ? 0.08 : 0.05), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: 0xCCCCCC).opacity(0.2), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("Search \(title) (⌘P)")
    }
}

struct ActivityIcon: View {
    let icon: CI
    var lit: Bool = false
    @State private var hover = false

    var body: some View {
        Codicon(icon, size: 24, color: (lit || hover) ? VS.activityFg : VS.activityInactive)
            .frame(width: VS.activityBarWidth, height: VS.activityBarWidth)
            .contentShape(Rectangle())
            .onHover { hover = $0 }
    }
}

struct ActivityItem: View {
    let icon: CI
    let help: String
    let active: Bool
    let indicator: Color
    var badge: String? = nil
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Codicon(icon, size: 24, color: (active || hover) ? VS.activityFg : VS.activityInactive)
                .frame(width: VS.activityBarWidth, height: VS.activityBarWidth)
                // modern UI: a rounded square behind the active icon instead of the line on the left
                .background {
                    if VS.modern && (active || hover) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(active ? Color(hex: 0x313233) : VS.listHover)
                            .frame(width: 32, height: 32)
                    }
                }
                .overlay(alignment: .leading) {
                    if active && !VS.modern { indicator.frame(width: 2) }
                }
                .overlay(alignment: .bottomTrailing) {
                    if let b = badge {
                        Text(b)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .frame(minWidth: 16, minHeight: 16)
                            .background(VS.accent, in: Circle())
                            .padding(.trailing, 8).padding(.bottom, 8)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

struct StatusItem<Content: View>: View {
    let fg: Color
    let help: String
    @ViewBuilder let content: () -> Content
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) { content() }
                .foregroundStyle(fg)
                .lineLimit(1)
                .padding(.horizontal, 5)
                .frame(height: VS.statusBarHeight)
                .background(hover ? Color.white.opacity(0.12) : Color.clear)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 2)
        .onHover { hover = $0 }
        .help(help)
    }
}

// "Ln 12, Col 5": observes only the cursor, so moving it redraws just this item
struct CursorStatusItem: View {
    let fg: Color
    @ObservedObject var cursor: CursorStatus

    var body: some View {
        StatusItem(fg: fg, help: "Go to Line/Column") {
            Text(cursor.selected > 0
                 ? "Ln \(cursor.line), Col \(cursor.column) (\(cursor.selected) selected)"
                 : "Ln \(cursor.line), Col \(cursor.column)")
        } action: { ExtraCommand.goToLine.send() }
    }
}
