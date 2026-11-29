import Foundation

/// 压缩包本身的元信息，来自 `7zz l -slt` 的头部区块。
struct ArchiveInfo {
    var url: URL
    var type: String = "?"
    var physicalSize: Int64 = 0
    var headersSize: Int64 = 0
    var method: String = ""
    var solid: Bool = false
    var entries: Int = 0
    var totalSize: Int64 = 0

    /// 压缩节省比例，0…1
    var savedRatio: Double {
        guard totalSize > 0, physicalSize > 0, physicalSize < totalSize else { return 0 }
        return 1 - Double(physicalSize) / Double(totalSize)
    }
}

/// 包内一个条目。
struct ArchiveEntry {
    var path: String
    var size: Int64 = 0
    var packedSize: Int64 = 0
    var modified: Date?
    var crc: String = ""
    var method: String = ""
    var encrypted: Bool = false
    var isDirectory: Bool = false

    var name: String { (path as NSString).lastPathComponent }
    var ext: String { (name as NSString).pathExtension.lowercased() }
}

/// 树节点。目录节点可能是压缩包里没显式记录的隐式目录，所以 entry 可为 nil。
final class FileNode: NSObject, Identifiable {
    let name: String
    let path: String
    let isDirectory: Bool
    let entry: ArchiveEntry?
    weak var parent: FileNode?
    var children: [FileNode] = []

    var id: String { path }

    init(name: String, path: String, isDirectory: Bool, entry: ArchiveEntry? = nil) {
        self.name = name
        self.path = path
        self.isDirectory = isDirectory
        self.entry = entry
    }

    /// 目录的累计大小（惰性算一次缓存住）
    private var cachedTotal: Int64?
    var totalSize: Int64 {
        if let cachedTotal { return cachedTotal }
        let value: Int64
        if isDirectory {
            value = children.reduce(0) { $0 + $1.totalSize }
        } else {
            value = entry?.size ?? 0
        }
        cachedTotal = value
        return value
    }

    private var cachedCount: Int?
    /// 文件个数（目录则为内部文件总数）
    var fileCount: Int {
        if let cachedCount { return cachedCount }
        let value = isDirectory ? children.reduce(0) { $0 + $1.fileCount } : 1
        cachedCount = value
        return value
    }

    /// 把扁平条目列表拼成树。
    static func buildTree(from entries: [ArchiveEntry]) -> [FileNode] {
        let root = FileNode(name: "", path: "", isDirectory: true)
        var index: [String: FileNode] = ["": root]

        func node(forDirectory path: String) -> FileNode {
            if let existing = index[path] { return existing }
            let name = (path as NSString).lastPathComponent
            let parentPath = (path as NSString).deletingLastPathComponent
            let parent = node(forDirectory: parentPath)
            let created = FileNode(name: name, path: path, isDirectory: true)
            created.parent = parent
            parent.children.append(created)
            index[path] = created
            return created
        }

        for entry in entries {
            let trimmed = entry.path.hasSuffix("/") ? String(entry.path.dropLast()) : entry.path
            guard !trimmed.isEmpty else { continue }
            if entry.isDirectory {
                let dir = node(forDirectory: trimmed)
                // 目录条目本身可能带时间，补进已有节点（entry 是 let，无法回填，跳过）
                _ = dir
            } else {
                let parentPath = (trimmed as NSString).deletingLastPathComponent
                let parent = node(forDirectory: parentPath)
                let file = FileNode(
                    name: (trimmed as NSString).lastPathComponent,
                    path: trimmed,
                    isDirectory: false,
                    entry: entry
                )
                file.parent = parent
                parent.children.append(file)
            }
        }

        sortRecursively(root)
        return root.children
    }

    private static func sortRecursively(_ node: FileNode) {
        node.children.sort { a, b in
            if a.isDirectory != b.isDirectory { return a.isDirectory }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        for child in node.children { sortRecursively(child) }
    }

    /// 树里拍平，便于按路径查找
    func flatten(into result: inout [FileNode]) {
        for child in children {
            result.append(child)
            child.flatten(into: &result)
        }
    }
}
