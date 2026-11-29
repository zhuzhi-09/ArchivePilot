import AppKit
import SwiftUI

struct AlertPayload: Identifiable {
    let id = UUID()
    var title: String
    var message: String
    var revealURL: URL? = nil
}

enum PreviewState: Equatable {
    case empty
    case loading(Int64)
    case ready(URL)
    case message(String)

    static func == (lhs: PreviewState, rhs: PreviewState) -> Bool {
        switch (lhs, rhs) {
        case (.empty, .empty): return true
        case let (.loading(a), .loading(b)): return a == b
        case let (.ready(a), .ready(b)): return a == b
        case let (.message(a), .message(b)): return a == b
        default: return false
        }
    }
}

@MainActor
final class ArchiveStore: ObservableObject {
    @Published private(set) var info: ArchiveInfo?
    @Published private(set) var roots: [FileNode] = []
    @Published var selection: FileNode?
    @Published private(set) var isLoading = false
    @Published private(set) var loadError: String?
    @Published private(set) var previewState: PreviewState = .empty
    @Published var alert: AlertPayload?
    @Published private(set) var loadToken = UUID()
    @Published var query: String = "" {
        didSet { rebuildVisibleTree() }
    }
    private var fullRoots: [FileNode] = []

    private var entries: [ArchiveEntry] = []
    private var password: String?
    private var sessionDir: URL?
    private var previewTask: Task<Void, Never>?
    private var previewCache: [String: URL] = [:]
    private var nodesByPath: [String: FileNode] = [:]

    var statusSummary: String {
        guard let info else { return "拖一个压缩包进来，或按 ⌘O 打开" }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        let raw = formatter.string(fromByteCount: info.totalSize)
        let packed = formatter.string(fromByteCount: info.physicalSize)
        let saved = Int((info.savedRatio * 100).rounded())
        var parts = ["\(info.entries) 个文件", "原始 \(raw)", "压缩后 \(packed)"]
        if info.totalSize > 0 { parts.append("省 \(saved)%") }
        if info.solid { parts.append("固实") }
        return parts.joined(separator: "  ·  ")
    }

    var archiveTitle: String {
        info?.url.lastPathComponent ?? "ArchivePilot"
    }

    var archiveSubtitle: String {
        guard let info else { return "未打开压缩包" }
        var bits = [info.type.uppercased()]
        if !info.method.isEmpty { bits.append(info.method) }
        return bits.joined(separator: " · ")
    }

    // MARK: - 打开

    func presentOpenPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "选择要查看的压缩包"
        panel.prompt = "打开"
        if panel.runModal() == .OK, let url = panel.url {
            Task { await open(url: url) }
        }
    }

    func open(url: URL) async {
        isLoading = true
        loadError = nil
        previewTask?.cancel()
        selection = nil
        previewState = .empty
        previewCache.removeAll()
        password = nil
        defer { isLoading = false }

        do {
            let result = try await SevenZip.list(archive: url, password: password)
            apply(result.0, result.1)
        } catch let error as SevenZipError where error.needsPassword {
            if let provided = await promptPassword(fileName: url.lastPathComponent) {
                password = provided
                do {
                    let result = try await SevenZip.list(archive: url, password: password)
                    apply(result.0, result.1)
                    return
                } catch {
                    loadError = error.localizedDescription
                    info = nil
                    roots = []
                    return
                }
            }
            loadError = "已取消输入密码"
            info = nil
            roots = []
        } catch {
            loadError = error.localizedDescription
            info = nil
            roots = []
            roots = []
        }
    }

    private func apply(_ info: ArchiveInfo, _ entries: [ArchiveEntry]) {
        self.info = info
        self.entries = entries
        let tree = FileNode.buildTree(from: entries)
        self.fullRoots = tree
        var index: [String: FileNode] = [:]
        var flat: [FileNode] = []
        for node in tree { flat.append(node); node.flatten(into: &flat) }
        for node in flat { index[node.path] = node }
        self.nodesByPath = index
        if !query.isEmpty { query = "" }
        rebuildVisibleTree()
        self.loadError = nil
        setupSessionDir()
    }

    private func rebuildVisibleTree() {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if keyword.isEmpty {
            roots = fullRoots
        } else {
            var flat: [FileNode] = []
            for node in fullRoots {
                flat.append(node)
                node.flatten(into: &flat)
            }
            roots = flat.filter { $0.path.localizedCaseInsensitiveContains(keyword) }
        }
        loadToken = UUID()
    }

    private func setupSessionDir() {
        guard let info else { return }
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ArchivePilot", isDirectory: true)
        let host = sanitize(info.url.lastPathComponent)
        let dir = base.appendingPathComponent(host, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        sessionDir = dir
    }

    private func sanitize(_ text: String) -> String {
        text.map { ch -> Character in
            if ch.isLetter || ch.isNumber || ch == "." || ch == "-" || ch == "_" { return ch }
            return "_"
        }.reduce(into: "") { $0.append($1) }
    }

    // MARK: - 预览

    func select(_ node: FileNode?) {
        selection = node
        previewTask?.cancel()

        guard let node else {
            previewState = .empty
            return
        }

        if node.isDirectory {
            previewState = .message("文件夹：\(node.fileCount) 个文件，解压后 \(format(node.totalSize))")
            return
        }

        guard let entry = node.entry else {
            previewState = .empty
            return
        }

        if let cached = previewCache[node.path] {
            previewState = .ready(cached)
            return
        }

        if entry.size > 2_000_000_000 {
            previewState = .message("文件太大（\(format(entry.size))），请直接解压后查看")
            return
        }

        previewState = .loading(entry.size)
        previewTask = Task { [weak self] in
            guard let self else { return }
            do {
                let url = try await self.cacheURL(for: node)
                guard !Task.isCancelled else { return }
                if self.selection?.path == node.path {
                    self.previewState = .ready(url)
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.previewState = .message("预览失败：\(error.localizedDescription)")
            }
        }
    }

    /// 把条目解到会话缓存目录（已有缓存直接返回）
    private func cacheURL(for node: FileNode) async throws -> URL {
        if let cached = previewCache[node.path] { return cached }
        guard let archive = info?.url, let sessionDir else {
            throw SevenZipError.parse("会话缓存目录未就绪")
        }
        let destination = sessionDir.appendingPathComponent(sanitize(node.path))
        do {
            try await SevenZip.extract(
                archive: archive,
                entry: node.path,
                to: destination,
                password: password
            )
        } catch let error as SevenZipError where error.needsPassword && password == nil {
            guard let provided = await promptPassword(fileName: archive.lastPathComponent) else {
                throw error
            }
            password = provided
            try await SevenZip.extract(
                archive: archive,
                entry: node.path,
                to: destination,
                password: provided
            )
        }
        previewCache[node.path] = destination
        return destination
    }

    /// 按包内路径选中（命令行调试、之后做搜索跳转也用得上）
    func selectNode(path: String) {
        guard let node = nodesByPath[path] else { return }
        select(node)
    }

    /// 双击：确保已解出缓存，然后用默认程序打开
    func open(node: FileNode?) {
        guard let node, !node.isDirectory else { return }
        select(node)
        Task { [weak self] in
            guard let self else { return }
            if let url = try? await self.cacheURL(for: node) {
                NSWorkspace.shared.open(url)
            }
        }
    }

    func openExternally() {
        guard case let .ready(url) = previewState else { return }
        NSWorkspace.shared.open(url)
    }

    func revealPreviewInFinder() {
        guard case let .ready(url) = previewState else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: - 解压

    func extractSelection() {
        guard let archive = info?.url else { return }
        let paths = selectedPaths()
        guard !paths.isEmpty else {
            alert = AlertPayload(title: "还没选文件", message: "先在左侧选中要解压的文件或文件夹。")
            return
        }
        Task {
            guard let destination = await chooseDirectory() else { return }
            await performExtract(archive: archive, entries: paths, to: destination)
        }
    }

    func extractAll() {
        guard let archive = info?.url else { return }
        Task {
            guard let destination = await chooseDirectory() else { return }
            await performExtract(archive: archive, entries: [], to: destination)
        }
    }

    /// 直接解到指定目录（命令行 / 脚本用，不弹面板）
    func extractAll(to destination: URL) async {
        guard let archive = info?.url else { return }
        await performExtract(archive: archive, entries: [], to: destination)
    }

    private func performExtract(archive: URL, entries: [String], to destination: URL) async {
        isLoading = true
        defer { isLoading = false }
        do {
            try await SevenZip.extract(
                archive: archive,
                entries: entries,
                to: destination,
                password: password
            )
            alert = AlertPayload(
                title: "解压完成",
                message: entries.isEmpty
                    ? "已全部解压到：\n\(destination.path)"
                    : "已解压 \(entries.count) 项到：\n\(destination.path)",
                revealURL: destination
            )
        } catch let error as SevenZipError where error.needsPassword {
            if let provided = await promptPassword(fileName: archive.lastPathComponent) {
                password = provided
                do {
                    try await SevenZip.extract(archive: archive, entries: entries, to: destination, password: password)
                    alert = AlertPayload(title: "解压完成", message: "已解压到：\n\(destination.path)", revealURL: destination)
                    return
                } catch {
                    alert = AlertPayload(title: "解压失败", message: error.localizedDescription)
                    return
                }
            }
            alert = AlertPayload(title: "解压失败", message: "需要密码才能解压。")
        } catch {
            alert = AlertPayload(title: "解压失败", message: error.localizedDescription)
        }
    }

    private func selectedPaths() -> [String] {
        guard let selection else { return [] }
        return [selection.path]
    }

    private func chooseDirectory() async -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "选择解压到的位置"
        panel.prompt = "解压到此处"
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    private func promptPassword(fileName: String) async -> String? {
        let alert = NSAlert()
        alert.messageText = "需要密码"
        alert.informativeText = "「\(fileName)」已加密，请输入密码。"
        alert.addButton(withTitle: "确定")
        alert.addButton(withTitle: "取消")

        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = "密码"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else { return nil }
        let value = field.stringValue
        return value.isEmpty ? nil : value
    }

    // MARK: - 工具

    private func format(_ size: Int64) -> String {
        Bytes.string(size)
    }
}
