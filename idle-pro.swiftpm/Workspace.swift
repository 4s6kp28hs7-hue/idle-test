import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Native text prompt

enum Prompt {
    static func topController() -> UIViewController? {
        var top = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }
            .first { $0.isKeyWindow }?.rootViewController
        while let p = top?.presentedViewController { top = p }
        return top
    }
    
    static func ask(title: String, message: String?, text: String, selection: NSRange,
                    okTitle: String, onOK: @escaping (String) -> Void) {
        guard let top = topController() else { return }
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addTextField { tf in
            tf.text = text
            tf.autocapitalizationType = .none
            tf.autocorrectionType = .no
            tf.spellCheckingType = .no
            tf.smartQuotesType = .no
            tf.smartDashesType = .no
            tf.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        let ok = UIAlertAction(title: okTitle, style: .default) { [weak alert] _ in
            onOK(alert?.textFields?.first?.text ?? "")
        }
        alert.addAction(ok)
        alert.preferredAction = ok
        top.present(alert, animated: true) {
            guard let tf = alert.textFields?.first else { return }
            if let s = tf.position(from: tf.beginningOfDocument, offset: selection.location),
               let e = tf.position(from: s, offset: selection.length) {
                tf.selectedTextRange = tf.textRange(from: s, to: e)
            }
        }
    }
}

// MARK: - Workspace (real files on disk, also iCloud Drive)

// One row of the Explorer tree
struct TreeRow: Identifiable {
    let path: String        // relative to the workspace folder, e.g. "lessons/loops.py"
    let name: String
    let depth: Int
    let isFolder: Bool
    var id: String { (isFolder ? "d:" : "f:") + path }
}

final class Workspace: ObservableObject {
    // Files are identified by their path inside the folder ("main.py", "lessons/loops.py")
    @Published var names: [String] = []
    @Published var folders: [String] = []
    @Published var expanded: Set<String> = [] {
        didSet { UserDefaults.standard.set(Array(expanded), forKey: expandedKey) }
    }
    @Published var openNames: [String] = []
    @Published var activeName: String?
    @Published var folderTitle = "Local"
    @Published var isExternal = false
    @Published var isICloud = false
    @Published var reloadToken = 0
    @Published var notice: String?
    // Remote - SSH: the folder is a copy of a remote one; every change is sent back (RemoteSession)
    @Published private(set) var remoteTitle: String?
    var remoteOps: ((RemoteFileOp) -> Void)?
    @Published var breakpoints: [String: [Int]] = [:] {
        didSet {
            if let d = try? JSONEncoder().encode(breakpoints) {
                UserDefaults.standard.set(d, forKey: "ws.bps.v2")
            }
        }
    }
    
    // Contents are NOT @Published: typing doesn't redraw the whole interface
    private var contents: [String: String] = [:]
    private var dirty = Set<String>()
    private var saveWork: DispatchWorkItem?
    private var root: URL = Workspace.localRoot
    private var scoped: URL?
    private let io = DispatchQueue(label: "ws.io")
    private let bookmarkKey = "ws.bookmark.v1"
    
    // Text files shown in the Explorer and opened in the editor
    static let textExtensions: Set<String> = [
        "py", "ipynb", "txt", "csv", "tsv", "json", "md", "yaml", "yml", "toml", "ini", "cfg",
        "xml", "html", "htm", "css", "js", "mjs", "svg", "sql", "log",
        // languages run on a remote host (Remote - SSH)
        "c", "h", "cpp", "hpp", "cc", "cxx", "java", "go", "rs", "swift", "kt", "ts", "tsx", "jsx",
        "sh", "bash", "zsh", "rb", "php", "pl", "lua", "r", "env", "gitignore"
    ]
    
    static func ext(_ name: String) -> String { (name as NSString).pathExtension.lowercased() }
    static func isText(_ name: String) -> Bool { textExtensions.contains(ext(name)) }
    static func isPython(_ name: String) -> Bool { ext(name) == "py" }
    // files the Run button can run: Python, JavaScript (like node) and SQL (SQLite)
    static func isRunnable(_ name: String) -> Bool { ["py", "js", "mjs", "sql"].contains(ext(name)) }
    static func displayName(_ path: String) -> String { (path as NSString).lastPathComponent }
    // Folder that contains a path ("" = top level)
    static func parent(_ path: String) -> String {
        let p = (path as NSString).deletingLastPathComponent
        return p == "/" ? "" : p
    }
    static func join(_ folder: String, _ name: String) -> String { folder.isEmpty ? name : folder + "/" + name }
    
    static var localRoot: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Python", isDirectory: true)
    }
    
    static let sample = """
    # Welcome! Press Run (⌘R) or Debug
    def add(a, b):
        result = a + b
        return result
    
    total = 0
    for i in range(1, 4):
        total = add(total, i)
        print(f"i={i} total={total}")
    """
    
    var locationLabel: String {
        if remoteTitle != nil { return "Remote folder (SSH)" }
        return isICloud ? "iCloud Drive" : (isExternal ? "Custom folder" : "App storage")
    }
    
    // Folders in the app's own storage other than "Local" (the repositories cloned from GitHub)
    private var appFolder: String?
    private let appFolderKey = "ws.appFolder.v1"
    
    static var reposRoot: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Repos", isDirectory: true)
    }
    
    // What the breakpoints, the open folders… of this folder are saved under
    private var scopeKey: String {
        if let r = remoteTitle { return "Remote:" + r }
        if isExternal { return folderTitle }
        if let a = appFolder { return "Repo:" + a }
        return "Locale"
    }
    
    var rootURL: URL { root }
    @Published private(set) var rootPath = ""
    
    private var expandedKey: String { "ws.expanded." + scopeKey }
    
    init() {
        LaunchGuard.mark("folder")
        try? FileManager.default.createDirectory(at: Workspace.localRoot, withIntermediateDirectories: true)
        migrateLegacy()
        if let a = UserDefaults.standard.string(forKey: appFolderKey) {
            let u = Workspace.reposRoot.appendingPathComponent(a, isDirectory: true)
            if FileManager.default.fileExists(atPath: u.path) {
                root = u
                appFolder = a
            } else {
                UserDefaults.standard.removeObject(forKey: appFolderKey)
            }
        }
        if appFolder != nil {
            setExternal(false)
        } else if let data = UserDefaults.standard.data(forKey: bookmarkKey), !useBookmark(data) {
            UserDefaults.standard.removeObject(forKey: bookmarkKey)
            notice = "I can no longer access the chosen folder, so the local one is being used. Choose the folder again from the folder button."
        }
        rootPath = root.path
        if let d = UserDefaults.standard.data(forKey: "ws.bps.v2"),
           let b = try? JSONDecoder().decode([String: [Int]].self, from: d) {
            breakpoints = b
        }
        loadExpanded()
        if isExternal {
            // a folder chosen in Files (often iCloud Drive) can be slow to answer: the app opens
            // at once with an empty Explorer and the files appear as soon as they're read
            refreshInBackground(preloadFirst: true) { [weak self] in self?.finishLoad() }
        } else {
            refresh()
            finishLoad()
        }
    }
    
    private func loadExpanded() {
        expanded = Set(UserDefaults.standard.stringArray(forKey: expandedKey) ?? [])
    }
    
    // MARK: Folder
    
    private func useBookmark(_ data: Data) -> Bool {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil,
                                 bookmarkDataIsStale: &stale),
              url.startAccessingSecurityScopedResource() else { return false }
        stopScope()
        scoped = url
        root = url
        setExternal(true)
        if stale, let nd = try? url.bookmarkData() { UserDefaults.standard.set(nd, forKey: bookmarkKey) }
        return true
    }
    
    private func setExternal(_ ext: Bool) {
        isExternal = ext
        if ext { appFolder = nil }
        folderTitle = ext || appFolder != nil ? root.lastPathComponent : "Local"
        rootPath = root.path
        isICloud = ext && (root.path.contains("Mobile Documents") || root.path.contains("CloudDocs"))
    }
    
    private func stopScope() {
        scoped?.stopAccessingSecurityScopedResource()
        scoped = nil
    }
    
    func chooseFolder(_ url: URL) {
        flush(sync: true)
        guard url.startAccessingSecurityScopedResource() else {
            notice = "I can't access that folder."; return
        }
        guard let bm = try? url.bookmarkData() else {
            url.stopAccessingSecurityScopedResource()
            notice = "Couldn't save access to the folder."; return
        }
        stopScope()
        scoped = url
        root = url
        setExternal(true)
        UserDefaults.standard.set(bm, forKey: bookmarkKey)
        UserDefaults.standard.removeObject(forKey: appFolderKey)
        resetOpen()
        loadExpanded()
        refresh()
        if let f = names.first(where: Workspace.isPython) ?? names.first { open(f) }
    }
    
    func useLocal() {
        flush(sync: true)
        stopScope()
        appFolder = nil
        UserDefaults.standard.removeObject(forKey: appFolderKey)
        root = Workspace.localRoot
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        setExternal(false)
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
        resetOpen()
        loadExpanded()
        refresh()
        finishLoad()
    }
    
    // MARK: Remote - SSH

    // Opens the local copy of a remote folder (not remembered at the next launch)
    func openMirror(_ dir: URL, title: String) {
        flush(sync: true)
        stopScope()
        root = dir
        appFolder = nil
        remoteTitle = title
        isExternal = false
        isICloud = false
        folderTitle = title
        rootPath = root.path
        resetOpen()
        loadExpanded()
        refresh()
        if let f = names.first(where: Workspace.isPython) ?? names.first { open(f) }
    }

    // Back to the folder that was open before the remote one
    func leaveMirror() {
        guard remoteTitle != nil else { return }
        flush(sync: true)
        remoteOps = nil
        remoteTitle = nil
        if let a = UserDefaults.standard.string(forKey: appFolderKey) {
            openRepoFolder(a)
        } else if let data = UserDefaults.standard.data(forKey: bookmarkKey), useBookmark(data) {
            resetOpen()
            loadExpanded()
            refresh()
            finishLoad()
        } else {
            useLocal()
        }
    }

    // Files changed on the remote host: written in the copy without sending them back
    func applyRemoteChanges(writes: [String: String], deletes: [String]) {
        var openChanged = false
        for (path, text) in writes {
            let u = url(path)
            try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            Workspace.coordWrite(text, to: u)
            if contents[path] != nil, dirty.contains(path) == false {
                contents[path] = text
                if openNames.contains(path) { openChanged = true }
            }
        }
        for p in deletes {
            _ = removeItem(p)
            forget(p)
        }
        refresh()
        if openChanged { reloadToken += 1 }
    }

    // Opens a folder of Repos/ (a repository cloned from GitHub)
    func openRepoFolder(_ name: String) {
        flush(sync: true)
        stopScope()
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
        let u = Workspace.reposRoot.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        root = u
        appFolder = name
        UserDefaults.standard.set(name, forKey: appFolderKey)
        setExternal(false)
        resetOpen()
        loadExpanded()
        refresh()
        if let f = names.first(where: Workspace.isPython) ?? names.first { open(f) }
    }
    
    // The repositories already cloned on this iPad
    static func clonedRepos() -> [String] {
        let items = (try? FileManager.default.contentsOfDirectory(at: reposRoot, includingPropertiesForKeys: nil)) ?? []
        return items.map(\.lastPathComponent).filter { !$0.hasPrefix(".") }.sorted()
    }
    
    private func resetOpen() {
        contents = [:]
        dirty.removeAll()
        openNames = []
        activeName = nil
        reloadToken += 1
    }
    
    private func finishLoad() {
        if names.isEmpty && !isExternal {
            Workspace.coordWrite(Workspace.sample, to: url("main.py"))
            refresh()
        }
        if openNames.isEmpty, let f = names.first(where: Workspace.isPython) ?? names.first { open(f) }
    }
    
    private struct LegacyFile: Codable { var id: UUID; var name: String; var content: String }
    
    private func migrateLegacy() {
        let k = "ws.files.v1"
        guard let d = UserDefaults.standard.data(forKey: k),
              let old = try? JSONDecoder().decode([LegacyFile].self, from: d) else { return }
        let fm = FileManager.default
        for f in old {
            let u = Workspace.localRoot.appendingPathComponent(f.name)
            if !fm.fileExists(atPath: u.path) { Workspace.coordWrite(f.content, to: u) }
        }
        UserDefaults.standard.removeObject(forKey: k)
    }
    
    // MARK: Coordinated read / write (needed for iCloud)
    
    static func coordRead(_ u: URL) -> String? {
        var result: String?
        var err: NSError?
        NSFileCoordinator().coordinate(readingItemAt: u, options: [], error: &err) { x in
            result = try? String(contentsOf: x, encoding: .utf8)
        }
        return result
    }
    
    static func coordWrite(_ text: String, to u: URL) {
        var err: NSError?
        NSFileCoordinator().coordinate(writingItemAt: u, options: .forReplacing, error: &err) { x in
            try? text.write(to: x, atomically: true, encoding: .utf8)
        }
    }
    
    private func url(_ path: String) -> URL { root.appendingPathComponent(path) }
    // "Locale" is kept internally so data saved by earlier versions still matches
    private func bkey(_ path: String) -> String { "\(scopeKey)/\(path)" }
    // Key used to tie things (breakpoints, PDF) to a file
    func fileKey(_ name: String) -> String { bkey(name) }
    
    // MARK: Reading the folder (with subfolders)
    
    private func scan(_ dir: URL, _ prefix: String, _ depth: Int,
                      _ files: inout Set<String>, _ dirs: inout Set<String>) {
        Workspace.scanFolder(dir, prefix, depth, &files, &dirs)
    }
    
    // Lists the text files and the folders (it touches nothing of the workspace: it can run in the background)
    static func scanFolder(_ dir: URL, _ prefix: String, _ depth: Int,
                           _ files: inout Set<String>, _ dirs: inout Set<String>) {
        guard depth < 8 else { return }
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        for u in items {
            var n = u.lastPathComponent
            if n.hasPrefix(".") && n.hasSuffix(".icloud") {
                // iCloud file not downloaded yet
                try? fm.startDownloadingUbiquitousItem(at: u)
                n = String(n.dropFirst().dropLast(7))
                if Workspace.isText(n) { files.insert(prefix + n) }
                continue
            }
            if n.hasPrefix(".") || n == "__pycache__" { continue }
            let isDir = (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir {
                let p = prefix + n
                dirs.insert(p)
                scanFolder(u, p + "/", depth + 1, &files, &dirs)
            } else if Workspace.isText(n) {
                files.insert(prefix + n)
            }
        }
    }
    
    private static func sorted(_ s: Set<String>) -> [String] {
        s.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }
    
    func refresh() {
        var found = Set<String>()
        var dirs = Set<String>()
        scan(root, "", 0, &found, &dirs)
        names = Workspace.sorted(found)
        folders = Workspace.sorted(dirs)
        openNames.removeAll { !found.contains($0) }
        if let a = activeName, !found.contains(a) { activeName = openNames.last }
        for n in openNames where !dirty.contains(n) {
            if let c = Workspace.coordRead(url(n)), c != contents[n] {
                contents[n] = c
                reloadToken += 1
            }
        }
    }
    
    // MARK: Explorer tree
    
    // Visible rows: folders first, then files, each level sorted by name; closed folders hide their content
    var tree: [TreeRow] {
        var subdirs: [String: [String]] = [:]
        var files: [String: [String]] = [:]
        for d in folders { subdirs[Workspace.parent(d), default: []].append(d) }
        for f in names { files[Workspace.parent(f), default: []].append(f) }
        var rows: [TreeRow] = []
        func add(_ folder: String, _ depth: Int) {
            for d in subdirs[folder] ?? [] {
                rows.append(TreeRow(path: d, name: Workspace.displayName(d), depth: depth, isFolder: true))
                if expanded.contains(d) { add(d, depth + 1) }
            }
            for f in files[folder] ?? [] {
                rows.append(TreeRow(path: f, name: Workspace.displayName(f), depth: depth, isFolder: false))
            }
        }
        add("", 0)
        return rows
    }
    
    func toggleExpanded(_ folder: String) {
        if expanded.contains(folder) { expanded.remove(folder) } else { expanded.insert(folder) }
    }
    
    func collapseAll() { expanded = [] }
    
    // Opens every folder above a file, so it's visible in the Explorer
    func reveal(_ path: String) {
        var p = Workspace.parent(path)
        var add = Set<String>()
        while !p.isEmpty {
            add.insert(p)
            p = Workspace.parent(p)
        }
        if !add.isSubset(of: expanded) { expanded.formUnion(add) }
    }
    
    // MARK: Saving
    
    func setContent(_ name: String, _ text: String) {
        contents[name] = text
        NotificationCenter.default.post(name: .workspaceTextChanged, object: name)     // the Live Preview follows
        dirty.insert(name)
        saveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.flush() }
        saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w)
    }
    
    func flush(sync: Bool = false) {
        saveWork?.cancel()
        guard !dirty.isEmpty else { return }
        let pairs: [(String, String)] = dirty.compactMap { n in contents[n].map { (n, $0) } }
        let jobs: [(URL, String)] = pairs.map { (url($0.0), $0.1) }
        if let op = remoteOps { for (n, t) in pairs { op(.write(n, t)) } }
        if !pairs.isEmpty {
            NotificationCenter.default.post(name: .workspaceSaved, object: nil, userInfo: ["files": pairs.map(\.0)])
        }
        dirty.removeAll()
        let work: () -> Void = { for (u, t) in jobs { Workspace.coordWrite(t, to: u) } }
        if sync { io.sync(execute: work) } else { io.async(execute: work) }
    }
    
    // Files written by a Python program (open("out.txt", "w")) or downloaded from GitHub
    // are saved in the folder, like on a computer
    func applyPythonWrites(_ files: [String: String]) {
        guard !files.isEmpty else { return }
        flush(sync: true)
        var openChanged = false
        for (path, text) in files {
            guard Workspace.isText(path), !path.hasPrefix(".."), !path.contains("/../") else { continue }
            let u = url(path)
            try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            Workspace.coordWrite(text, to: u)
            remoteOps?(.write(path, text))
            if contents[path] != nil {
                contents[path] = text
                if openNames.contains(path) { openChanged = true }
            }
        }
        refresh()
        if openChanged { reloadToken += 1 }
    }
    
    // MARK: File access
    
    func content(of name: String) -> String { contents[name] ?? "" }
    
    // The text of a file, also when it isn't open
    // A file for the Live Preview: what's in the editor (also not saved yet), otherwise the file on disk
    func previewData(_ path: String) -> Data? {
        if let t = contents[path] { return Data(t.utf8) }
        let u = url(path)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: u.path, isDirectory: &isDir), !isDir.boolValue else { return nil }
        return try? Data(contentsOf: u)
    }
    
    func readText(_ name: String) -> String { contents[name] ?? Workspace.coordRead(url(name)) ?? "" }
    
    func binding(for name: String) -> Binding<String> {
        Binding(get: { self.contents[name] ?? "" },
                set: { self.setContent(name, $0) })
    }
    
    // Same as allTextFiles, but the files that aren't open are read away from the interface
    // (a folder in iCloud Drive can take seconds to answer, and the app would freeze meanwhile).
    // It runs after the saves already queued, so Python always gets what was just written.
    //
    // forFile: the file being run. Only its folder (with the subfolders) and the files at the top of the
    // workspace are passed: that's what open("dati.txt") and import can reach, and a big iCloud folder
    // with every exercise took more than 30 seconds to read at every Run.
    // A file not changed since the last time isn't read again (its date is checked, which is instant).
    func loadTextFiles(forFile: String? = nil, _ done: @escaping ([String: String]) -> Void) {
        let scope = forFile.map(Workspace.parent) ?? ""
        let list = Array(names.filter { n in
            scope.isEmpty || n.hasPrefix(scope + "/") || !n.contains("/")
        }.prefix(300))
        let cached = contents
        let base = root
        io.async { [weak self] in
            let t0 = Date()
            var out: [String: String] = [:]
            var total = 0
            for n in list {
                guard let c = cached[n] ?? self?.readForPython(base, n) else { continue }
                total += c.utf8.count
                if total > 8_000_000 { break }
                out[n] = c
            }
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            DispatchQueue.main.async {
                if ms > 150 { Perf.note("Reading the files of the folder for Python: \(ms) ms") }
                done(out)
            }
        }
    }
    
    // Files read for Python, with the date they had: used only on the io queue
    private var diskCache: [String: (date: Date, text: String)] = [:]
    
    // A file for Python: from the cache if its date didn't change, otherwise read directly
    // (fast when iCloud has it on the iPad); only if that fails the coordinated read downloads it
    private func readForPython(_ base: URL, _ name: String) -> String? {
        let u = base.appendingPathComponent(name)
        let key = u.path
        let date = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if let d = date, let e = diskCache[key], e.date == d { return e.text }
        guard let text = (try? String(contentsOf: u, encoding: .utf8)) ?? Workspace.coordRead(u) else { return nil }
        if let d = date { diskCache[key] = (d, text) }
        return text
    }
    
    // Coming back to the app: the folder is read again away from the interface, then the list is updated
    // preloadFirst: at launch, the file that will be opened is read here too (not on the interface)
    func refreshInBackground(preloadFirst: Bool = false, _ then: (() -> Void)? = nil) {
        let base = root
        var open = openNames.filter { !dirty.contains($0) }
        io.async { [weak self] in
            let t0 = Date()
            var found = Set<String>()
            var dirs = Set<String>()
            Workspace.scanFolder(base, "", 0, &found, &dirs)
            if preloadFirst && open.isEmpty {
                let sortedFound = Workspace.sorted(found)
                if let f = sortedFound.first(where: Workspace.isPython) ?? sortedFound.first { open = [f] }
            }
            var texts: [String: String] = [:]
            for n in open where found.contains(n) {
                if let c = Workspace.coordRead(base.appendingPathComponent(n)) { texts[n] = c }
            }
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            DispatchQueue.main.async {
                guard let self = self, self.root == base else { return }
                if ms > 150 { Perf.note("Reading the folder: \(ms) ms") }
                let sortedNames = Workspace.sorted(found)
                if sortedNames != self.names { self.names = sortedNames }
                let sortedDirs = Workspace.sorted(dirs)
                if sortedDirs != self.folders { self.folders = sortedDirs }
                self.openNames.removeAll { !found.contains($0) }
                if let a = self.activeName, !found.contains(a) { self.activeName = self.openNames.last }
                for (n, c) in texts where !self.dirty.contains(n) && c != self.contents[n] {
                    let wasLoaded = self.contents[n] != nil
                    self.contents[n] = c
                    if wasLoaded { self.reloadToken += 1 }
                }
                then?()
            }
        }
    }
    
    // All the text files of the folder, so Python can open() them and import the other .py files
    func allTextFiles() -> [String: String] {
        var out: [String: String] = [:]
        var total = 0
        for n in names.prefix(300) {
            guard let c = contents[n] ?? Workspace.coordRead(url(n)) else { continue }
            total += c.utf8.count
            if total > 8_000_000 { break }
            out[n] = c
        }
        return out
    }
    
    // Every text file of the folder for Source Control (with no limit, unlike what Python gets)
    func textFilesForGit() -> [String: String] {
        var out: [String: String] = [:]
        for n in names {
            guard let c = contents[n] ?? Workspace.coordRead(url(n)) else { continue }
            out[n] = c
        }
        return out
    }
    
    func bps(for name: String) -> Set<Int> { Set(breakpoints[bkey(name)] ?? []) }
    
    func toggleBreakpoint(_ name: String, line: Int) {
        var s = bps(for: name)
        if s.contains(line) { s.remove(line) } else { s.insert(line) }
        breakpoints[bkey(name)] = s.sorted()
    }
    
    func open(_ name: String) {
        if contents[name] == nil {
            guard let c = Workspace.coordRead(url(name)) else {
                notice = "Couldn't read \(Workspace.displayName(name)). If it's on iCloud it may not be downloaded yet: try again in a few seconds."
                return
            }
            contents[name] = c
        }
        if !openNames.contains(name) { openNames.append(name) }
        activeName = name
        reveal(name)
    }
    
    func close(_ name: String) {
        flush()
        openNames.removeAll { $0 == name }
        if activeName == name { activeName = openNames.last }
    }
    
    // MARK: Creating
    
    // Removes characters that can't be in a file name
    private static func clean(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        s = String(s.drop { $0 == " " })
        return s
    }
    
    private func exists(_ path: String) -> Bool {
        let l = path.lowercased()
        return names.contains { $0.lowercased() == l } || folders.contains { $0.lowercased() == l }
    }
    
    // A name without an extension becomes a .py file; .txt, .csv, .json… are kept
    func newFile(named raw: String, in folder: String = "") {
        var name = Workspace.clean(raw)
        if name.hasPrefix(".") && name.count > 1 && !name.dropFirst().contains(".") { name = "" }
        guard !name.isEmpty, !name.hasPrefix(".") else { notice = "Please enter a file name."; return }
        if Workspace.ext(name).isEmpty { name += ".py" }
        guard Workspace.isText(name) else {
            notice = "Only text files can be created here (.py, .txt, .csv, .json, .md…)."; return
        }
        let path = Workspace.join(folder, name)
        guard !exists(path) else { notice = "\(name) already exists."; return }
        Workspace.coordWrite("", to: url(path))
        remoteOps?(.write(path, ""))
        contents[path] = ""
        names.append(path)
        names = Workspace.sorted(Set(names))
        open(path)
    }
    
    // A file written by Claude (Chat, Agent mode): the open editor shows it at once
    func agentWrite(_ path: String, _ text: String) {
        if contents[path] != nil {
            setContent(path, text)
            flush()
            objectWillChange.send()          // the editor reads the new text
        } else {
            applyPythonWrites([path: text])
        }
    }

    // File › New Jupyter Notebook: Untitled-1.ipynb, Untitled-2.ipynb…
    func newNotebook(in folder: String = "") {
        newUntitled("ipynb", text: NotebookFile.empty, in: folder)
    }

    // The "+" of the tabs: Untitled-1.py, Untitled-2.md… with a first text (empty by default)
    func newUntitled(_ ext: String, text: String = "", in folder: String = "") {
        var k = 1
        var path = Workspace.join(folder, "Untitled-1." + ext)
        while exists(path) {
            k += 1
            path = Workspace.join(folder, "Untitled-\(k)." + ext)
        }
        Workspace.coordWrite(text, to: url(path))
        remoteOps?(.write(path, text))
        contents[path] = text
        names.append(path)
        names = Workspace.sorted(Set(names))
        open(path)
    }

    func newFolder(named raw: String, in folder: String = "") {
        let name = Workspace.clean(raw)
        guard !name.isEmpty, !name.hasPrefix(".") else { notice = "Please enter a folder name."; return }
        let path = Workspace.join(folder, name)
        guard !exists(path) else { notice = "\(name) already exists."; return }
        do {
            try FileManager.default.createDirectory(at: url(path), withIntermediateDirectories: true)
        } catch {
            notice = "Couldn't create the folder."; return
        }
        remoteOps?(.mkdir(path))
        folders = Workspace.sorted(Set(folders + [path]))
        if !folder.isEmpty { expanded.insert(folder) }
        expanded.insert(path)
    }
    
    // MARK: Deleting
    
    private func removeItem(_ path: String) -> Bool {
        var ok = false
        var err: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url(path), options: .forDeleting, error: &err) { u in
            ok = (try? FileManager.default.removeItem(at: u)) != nil
        }
        return ok
    }
    
    private func forget(_ name: String) {
        dirty.remove(name)
        contents[name] = nil
        breakpoints[bkey(name)] = nil
        PDFStore.shared.remove(key: bkey(name))
        names.removeAll { $0 == name }
        openNames.removeAll { $0 == name }
        if activeName == name { activeName = openNames.last }
    }
    
    func delete(_ name: String) {
        _ = removeItem(name)
        remoteOps?(.delete(name))
        forget(name)
    }
    
    func deleteFolder(_ folder: String) {
        flush(sync: true)
        guard removeItem(folder) else { notice = "Couldn't delete the folder."; return }
        remoteOps?(.deleteFolder(folder))
        let prefix = folder + "/"
        for n in names where n.hasPrefix(prefix) { forget(n) }
        folders.removeAll { $0 == folder || $0.hasPrefix(prefix) }
        expanded = expanded.filter { $0 != folder && !$0.hasPrefix(prefix) }
    }
    
    // MARK: Renaming and moving
    
    private func moveItem(_ old: String, _ new: String) -> Bool {
        var moved = false
        var err: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url(old), options: .forMoving,
                                       writingItemAt: url(new), options: .forReplacing, error: &err) { o, d in
            moved = (try? FileManager.default.moveItem(at: o, to: d)) != nil
        }
        return moved
    }
    
    // Everything that remembers a file by its path follows it to the new path
    private func remapFile(_ old: String, _ new: String) {
        contents[new] = contents[old]; contents[old] = nil
        if dirty.remove(old) != nil { dirty.insert(new) }
        if let b = breakpoints[bkey(old)] { breakpoints[bkey(new)] = b; breakpoints[bkey(old)] = nil }
        PDFStore.shared.move(from: bkey(old), to: bkey(new))
        names = Workspace.sorted(Set(names.map { $0 == old ? new : $0 }))
        openNames = openNames.map { $0 == old ? new : $0 }
        if activeName == old { activeName = new }
    }
    
    // The new name keeps the old extension if none is given
    func rename(_ old: String, to raw: String) {
        var n = Workspace.clean(raw)
        guard !n.isEmpty else { return }
        if Workspace.ext(n).isEmpty { n += "." + Workspace.ext(old) }
        guard Workspace.isText(n) else { notice = "Only text files can be shown here (.py, .txt, .csv, .json, .md…)."; return }
        let new = Workspace.join(Workspace.parent(old), n)
        guard new != old else { return }
        guard new.lowercased() == old.lowercased() || !exists(new) else {
            notice = "A file with this name already exists."; return
        }
        flush(sync: true)
        guard moveItem(old, new) else { notice = "Couldn't rename the file."; return }
        remoteOps?(.rename(old, new))
        remapFile(old, new)
    }
    
    // Moves a file into another folder ("" = top level)
    func move(_ old: String, to folder: String) {
        let new = Workspace.join(folder, Workspace.displayName(old))
        guard new != old else { return }
        guard !exists(new) else { notice = "\(Workspace.displayName(old)) already exists in that folder."; return }
        flush(sync: true)
        guard moveItem(old, new) else { notice = "Couldn't move the file."; return }
        remoteOps?(.rename(old, new))
        remapFile(old, new)
        reveal(new)
    }
    
    func renameFolder(_ old: String, to raw: String) {
        let n = Workspace.clean(raw)
        guard !n.isEmpty, !n.hasPrefix(".") else { return }
        let new = Workspace.join(Workspace.parent(old), n)
        guard new != old else { return }
        guard new.lowercased() == old.lowercased() || !exists(new) else {
            notice = "A folder with this name already exists."; return
        }
        flush(sync: true)
        guard moveItem(old, new) else { notice = "Couldn't rename the folder."; return }
        remoteOps?(.rename(old, new))
        let prefix = old + "/"
        for f in names where f.hasPrefix(prefix) {
            remapFile(f, new + "/" + String(f.dropFirst(prefix.count)))
        }
        func mapped(_ d: String) -> String {
            if d == old { return new }
            if d.hasPrefix(prefix) { return new + "/" + String(d.dropFirst(prefix.count)) }
            return d
        }
        folders = Workspace.sorted(Set(folders.map(mapped)))
        expanded = Set(expanded.map(mapped))
    }
}

// MARK: - Folder picker

struct FolderPicker: UIViewControllerRepresentable {
    var onPick: (URL) -> Void
    
    func makeCoordinator() -> Coordinator { Coordinator(onPick) }
    
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let p = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        p.allowsMultipleSelection = false
        p.delegate = context.coordinator
        return p
    }
    
    func updateUIViewController(_ vc: UIDocumentPickerViewController, context: Context) {}
    
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        init(_ f: @escaping (URL) -> Void) { onPick = f }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let u = urls.first { onPick(u) }
        }
    }
}
