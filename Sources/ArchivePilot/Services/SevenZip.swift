import Foundation

enum SevenZipError: LocalizedError {
    case binaryMissing
    case failed(code: Int32, message: String)
    case parse(String)

    var errorDescription: String? {
        switch self {
        case .binaryMissing:
            return "找不到 7zz 可执行文件。请先在终端运行 brew install sevenzip。"
        case let .failed(code, message):
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "7zz 执行失败（退出码 \(code)）" : trimmed
        case let .parse(detail):
            return "无法解析 7zz 输出：\(detail)"
        }
    }

    var needsPassword: Bool {
        guard case let .failed(_, message) = self else { return false }
        let lower = message.lowercased()
        return lower.contains("wrong password")
            || lower.contains("encrypted archive")
            || lower.contains("password")
    }
}

/// 对 7zz 命令行的薄封装。所有解压/列举都走它，格式覆盖等于官方 7-Zip。
enum SevenZip {
    struct Output {
        var stdout: Data
        var stderr: String
        var code: Int32
    }

    static let candidates = [
        "/opt/homebrew/bin/7zz",
        "/usr/local/bin/7zz",
        "/usr/bin/7zz",
        "/Applications/Keka.app/Contents/MacOS/keka7zz"
    ]

    static var binaryPath: String? {
        candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func run(_ args: [String], password: String? = nil) async throws -> Output {
        guard let binary = binaryPath else { throw SevenZipError.binaryMissing }

        var arguments = args
        if let password, !password.isEmpty, arguments.count > 1 {
            arguments.insert("-p\(password)", at: 1)
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: error)
                    return
                }

                let group = DispatchGroup()
                var stdout = Data()
                var stderr = Data()

                DispatchQueue.global().async(group: group) {
                    stdout = outPipe.fileHandleForReading.readDataToEndOfFile()
                }
                DispatchQueue.global().async(group: group) {
                    stderr = errPipe.fileHandleForReading.readDataToEndOfFile()
                }

                group.wait()
                process.waitUntilExit()

                let text = String(data: stderr, encoding: .utf8) ?? ""
                continuation.resume(returning: Output(stdout: stdout, stderr: text, code: process.terminationStatus))
            }
        }
    }

    // MARK: - 列举

    static func list(archive: URL, password: String?) async throws -> (ArchiveInfo, [ArchiveEntry]) {
        let output = try await run(["l", "-slt", archive.path], password: password)
        guard let text = String(data: output.stdout, encoding: .utf8), !text.isEmpty else {
            throw SevenZipError.failed(code: output.code, message: output.stderr)
        }
        if output.code != 0 && !text.contains("----------") {
            throw SevenZipError.failed(code: output.code, message: output.stderr)
        }
        return try parseListing(text, archive: archive)
    }

    /// 解析 `7zz l -slt` 的输出。
    static func parseListing(_ text: String, archive: URL) throws -> (ArchiveInfo, [ArchiveEntry]) {
        var lines = text.components(separatedBy: "\n")
        var info = ArchiveInfo(url: archive)

        guard let separatorIndex = lines.firstIndex(where: { $0.hasPrefix("----------") }) else {
            throw SevenZipError.parse("缺少条目分隔行")
        }

        // 头部区块：从 "--" 后到分隔线前
        let headerLines = lines[..<separatorIndex]
        var headerStarted = false
        for line in headerLines {
            if line.hasPrefix("--") { headerStarted = true; continue }
            guard headerStarted, let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            switch key {
            case "Type": info.type = value.isEmpty ? "?" : value
            case "Physical Size": info.physicalSize = Int64(value) ?? 0
            case "Headers Size": info.headersSize = Int64(value) ?? 0
            case "Method": info.method = value
            case "Solid": info.solid = (value == "+")
            default: break
            }
        }

        // 条目区块
        var entries: [ArchiveEntry] = []
        var current: ArchiveEntry?

        func commit() {
            guard var entry = current else { return }
            entry.path = entry.path.trimmingCharacters(in: .whitespaces)
            if !entry.path.isEmpty { entries.append(entry) }
            current = nil
        }

        lines = Array(lines[separatorIndex...])
        lines.removeFirst()

        for line in lines {
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)

            if key == "Path" {
                commit()
                current = ArchiveEntry(path: value)
                continue
            }
            guard current != nil else { continue }

            switch key {
            case "Size":
                current?.size = Int64(value) ?? 0
            case "Packed Size":
                current?.packedSize = Int64(value) ?? 0
            case "Modified", "Created":
                if current?.modified == nil, let date = parseDate(value) { current?.modified = date }
            case "CRC":
                current?.crc = value
            case "Method":
                current?.method = value
            case "Encrypted":
                current?.encrypted = (value == "+")
            case "Folder", "Attributes":
                if value.contains("D") || value == "+" { current?.isDirectory = true }
            default:
                break
            }
        }
        commit()

        info.entries = entries.filter { !$0.isDirectory }.count
        info.totalSize = entries.reduce(Int64(0)) { $0 + ($1.isDirectory ? 0 : $1.size) }
        return (info, entries)
    }

    private static let dateFormatters: [DateFormatter] = {
        let patterns = ["yyyy-MM-dd HH:mm:ss.SSSSSSS", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"]
        return patterns.map { pattern in
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = pattern
            return formatter
        }
    }()

    static func parseDate(_ text: String) -> Date? {
        for formatter in dateFormatters {
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }

    // MARK: - 预览（解出单个文件到缓存）

    /// 用 `e -so` 把单个条目流式写到目标文件，不经过内存。
    static func extract(archive: URL, entry: String, to destination: URL, password: String?) async throws {
        guard let binary = binaryPath else { throw SevenZipError.binaryMissing }

        let parent = destination.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.removeItem(at: destination)
        }
        FileManager.default.createFile(atPath: destination.path, contents: nil)
        guard let handle = FileHandle(forWritingAtPath: destination.path) else {
            throw SevenZipError.parse("无法写入缓存文件")
        }
        defer { try? handle.close() }

        var args = ["e", "-so", "-y", archive.path, entry]
        if let password, !password.isEmpty {
            args = ["e", "-so", "-y", "-p\(password)", archive.path, entry]
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = args
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = handle
        let errPipe = Pipe()
        process.standardError = errPipe

        try process.run()

        let errorData = errPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let message = String(data: errorData, encoding: .utf8) ?? ""
        if process.terminationStatus != 0 {
            try? FileManager.default.removeItem(at: destination)
            throw SevenZipError.failed(code: process.terminationStatus, message: message)
        }
    }

    // MARK: - 解压到文件夹

    static func extract(
        archive: URL,
        entries: [String],
        to destination: URL,
        password: String?
    ) async throws {
        var args = ["x", "-y", "-o\(destination.path)", archive.path]
        args.append(contentsOf: entries)
        let output = try await run(args, password: password)
        if output.code != 0 {
            throw SevenZipError.failed(code: output.code, message: output.stderr)
        }
    }

    /// 只是探测一下这个条目能不能直接按文本读（用于判断是否给「用默认程序打开」兜底）
    static func isTextLike(entry: ArchiveEntry) -> Bool {
        let textExts: Set<String> = [
            "txt", "md", "markdown", "json", "xml", "yml", "yaml", "toml", "ini", "conf", "cfg",
            "log", "csv", "tsv", "swift", "c", "h", "cpp", "hpp", "m", "mm", "py", "rb", "go",
            "rs", "java", "kt", "js", "ts", "jsx", "tsx", "css", "scss", "html", "htm", "sh",
            "zsh", "bash", "plist", "strings", "sql", "gitignore", "env", "lock", "patch", "diff"
        ]
        return textExts.contains(entry.ext)
    }
}
