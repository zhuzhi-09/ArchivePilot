import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct FileTreeView: NSViewRepresentable {
    let roots: [FileNode]
    let token: UUID
    var flatMode: Bool = false
    @Binding var selection: FileNode?
    var onOpen: (FileNode) -> Void = { _ in }
    var onExtract: (FileNode) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(owner: self) }

    func makeNSView(context: Context) -> NSScrollView {
        let outline = NSOutlineView()
        outline.style = .inset
        outline.rowHeight = 26
        outline.indentationPerLevel = 15
        outline.headerView = nil
        outline.allowsMultipleSelection = false
        outline.allowsEmptySelection = true
        outline.floatsGroupRows = false
        outline.gridStyleMask = []
        outline.backgroundColor = .clear
        outline.selectionHighlightStyle = .regular

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        column.resizingMask = .autoresizingMask
        column.minWidth = 200
        outline.addTableColumn(column)
        outline.outlineTableColumn = column

        outline.dataSource = context.coordinator
        outline.delegate = context.coordinator
        outline.target = context.coordinator
        outline.doubleAction = #selector(Coordinator.handleDoubleClick)

        let menu = NSMenu()
        let extractItem = NSMenuItem(title: "解压所选…", action: #selector(Coordinator.contextExtract), keyEquivalent: "")
        extractItem.target = context.coordinator
        menu.addItem(extractItem)
        let copyItem = NSMenuItem(title: "拷贝包内路径", action: #selector(Coordinator.contextCopyPath), keyEquivalent: "")
        copyItem.target = context.coordinator
        menu.addItem(copyItem)
        outline.menu = menu

        let scroll = NSScrollView()
        scroll.documentView = outline
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay

        context.coordinator.outline = outline
        return scroll
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.owner = self
        guard let outline = context.coordinator.outline else { return }

        if context.coordinator.flatMode != flatMode {
            context.coordinator.flatMode = flatMode
            outline.reloadData()
        }

        if context.coordinator.token != token {
            context.coordinator.token = token
            outline.reloadData()
            for node in roots where node.isDirectory {
                outline.expandItem(node)
            }
        }

        if let target = selection {
            if context.coordinator.lastSelectionPath != target.path {
                context.coordinator.lastSelectionPath = target.path
                var ancestor = target.parent
                while let node = ancestor, !node.path.isEmpty {
                    outline.expandItem(node)
                    ancestor = node.parent
                }
                let row = outline.row(forItem: target)
                if row >= 0 {
                    outline.selectRowIndexes([row], byExtendingSelection: false)
                    outline.scrollRowToVisible(row)
                }
            }
        } else if context.coordinator.lastSelectionPath != nil {
            context.coordinator.lastSelectionPath = nil
            outline.deselectAll(nil)
        }
    }

    final class Coordinator: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate {
        var owner: FileTreeView
        weak var outline: NSOutlineView?
        var token = UUID()
        var flatMode = false
        var lastSelectionPath: String?

        init(owner: FileTreeView) {
            self.owner = owner
        }

        func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
            if let node = item as? FileNode { return node.children.count }
            return owner.roots.count
        }

        func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
            if let node = item as? FileNode { return node.children[index] }
            return owner.roots[index]
        }

        func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
            guard let node = item as? FileNode else { return false }
            return node.isDirectory && !node.children.isEmpty
        }

        func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
            guard let node = item as? FileNode else { return nil }
            let identifier = NSUserInterfaceItemIdentifier("FileRow")
            let cell: FileRowCell
            if let reused = outlineView.makeView(withIdentifier: identifier, owner: self) as? FileRowCell {
                cell = reused
            } else {
                cell = FileRowCell()
                cell.identifier = identifier
            }
            cell.configure(with: node, showParentPath: owner.flatMode)
            return cell
        }

        func outlineViewSelectionDidChange(_ notification: Notification) {
            guard let outline else { return }
            let row = outline.selectedRow
            let node = row >= 0 ? (outline.item(atRow: row) as? FileNode) : nil
            lastSelectionPath = node?.path
            let binding = owner.$selection
            DispatchQueue.main.async {
                binding.wrappedValue = node
            }
        }

        @objc func handleDoubleClick() {
            guard let outline else { return }
            let row = outline.clickedRow
            guard row >= 0, let node = outline.item(atRow: row) as? FileNode else { return }
            if node.isDirectory {
                if outline.isItemExpanded(node) {
                    outline.collapseItem(node)
                } else {
                    outline.expandItem(node)
                }
            } else {
                owner.onOpen(node)
            }
        }

        @objc func contextExtract() {
            guard let outline, let node = currentContextNode(outline) else { return }
            owner.onExtract(node)
        }

        @objc func contextCopyPath() {
            guard let outline, let node = currentContextNode(outline) else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(node.path, forType: .string)
        }

        private func currentContextNode(_ outline: NSOutlineView) -> FileNode? {
            var row = outline.clickedRow
            if row < 0 { row = outline.selectedRow }
            guard row >= 0 else { return nil }
            return outline.item(atRow: row) as? FileNode
        }
    }
}

/// 名字 + 图标 + 右对齐大小的单行单元。
final class FileRowCell: NSTableCellView {
    private let iconView = NSImageView()
    private let nameField = NSTextField(labelWithString: "")
    private let sizeField = NSTextField(labelWithString: "")
    private let badgeField = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        iconView.imageScaling = .scaleProportionallyDown
        addSubview(iconView)

        nameField.lineBreakMode = .byTruncatingMiddle
        nameField.font = .systemFont(ofSize: 13)
        nameField.textColor = .labelColor
        addSubview(nameField)

        sizeField.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        sizeField.textColor = .secondaryLabelColor
        sizeField.alignment = .right
        addSubview(sizeField)

        badgeField.font = .systemFont(ofSize: 10, weight: .medium)
        badgeField.textColor = .tertiaryLabelColor
        addSubview(badgeField)
    }

    func configure(with node: FileNode, showParentPath: Bool = false) {
        iconView.image = Self.icon(for: node)

        let parentPath = node.parent?.path ?? ""
        if showParentPath, !parentPath.isEmpty {
            let text = NSMutableAttributedString(
                string: node.name,
                attributes: [
                    .font: NSFont.systemFont(ofSize: 13),
                    .foregroundColor: NSColor.labelColor
                ]
            )
            text.append(NSAttributedString(
                string: "  \(parentPath)/",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 10.5),
                    .foregroundColor: NSColor.tertiaryLabelColor
                ]
            ))
            nameField.attributedStringValue = text
        } else {
            nameField.stringValue = node.name
            nameField.textColor = .labelColor
        }

        if node.isDirectory {
            sizeField.stringValue = node.fileCount > 0 ? "\(node.fileCount)" : ""
            badgeField.stringValue = ""
        } else if let entry = node.entry {
            sizeField.stringValue = Self.byteString(entry.size)
            badgeField.stringValue = entry.encrypted ? "🔒" : ""
        }
        needsLayout = true
        self.toolTip = node.path
    }

    override func layout() {
        super.layout()
        let height = bounds.height
        iconView.frame = NSRect(x: 2, y: (height - 16) / 2, width: 16, height: 16)

        let sizeWidth = sizeField.intrinsicContentSize.width
        sizeField.frame = NSRect(x: bounds.width - sizeWidth - 8, y: (height - 14) / 2, width: sizeWidth, height: 14)

        let badgeWidth = badgeField.stringValue.isEmpty ? 0 : badgeField.intrinsicContentSize.width + 4
        badgeField.frame = NSRect(x: bounds.width - sizeWidth - badgeWidth - 10, y: (height - 13) / 2, width: badgeWidth, height: 13)

        let nameX: CGFloat = 24
        let nameWidth = max(0, bounds.width - nameX - sizeWidth - badgeWidth - 16)
        nameField.frame = NSRect(x: nameX, y: (height - 17) / 2, width: nameWidth, height: 17)
    }

    private static func byteString(_ value: Int64) -> String {
        Bytes.string(value)
    }

    private static let iconCache = NSCache<NSString, NSImage>()

    private static func icon(for node: FileNode) -> NSImage? {
        if node.isDirectory {
            return symbol("folder.fill", tint: .systemBlue)
        }
        let ext = node.entry?.ext ?? ""
        let key = ext as NSString
        if let cached = iconCache.object(forKey: key) { return cached }
        let image: NSImage?
        switch ext {
        case "txt", "md", "markdown", "log", "rtf":
            image = symbol("doc.text", tint: .systemGray)
        case "json", "xml", "yml", "yaml", "toml", "plist", "ini", "conf", "cfg":
            image = symbol("curlybraces", tint: .systemPurple)
        case "swift", "c", "h", "cpp", "m", "mm", "py", "rb", "go", "rs", "java", "kt", "js", "ts", "sh", "zsh":
            image = symbol("chevron.left.forwardslash.chevron.right", tint: .systemIndigo)
        case "png", "jpg", "jpeg", "gif", "webp", "heic", "tiff", "bmp", "svg", "psd":
            image = symbol("photo", tint: .systemTeal)
        case "mp4", "mov", "mkv", "avi", "webm", "m4v":
            image = symbol("film", tint: .systemPink)
        case "mp3", "flac", "wav", "aac", "m4a", "ogg":
            image = symbol("music.note", tint: .systemRed)
        case "pdf":
            image = symbol("doc.richtext", tint: .systemOrange)
        case "zip", "7z", "rar", "tar", "gz", "xz", "bz2", "tgz", "dmg", "iso":
            image = symbol("archivebox", tint: .systemBrown)
        case "app", "exe", "pkg":
            image = symbol("shippingbox", tint: .systemOrange)
        default:
            image = symbol("doc", tint: .secondaryLabelColor)
        }
        if let image { iconCache.setObject(image, forKey: key) }
        return image
    }

    private static func symbol(_ name: String, tint: NSColor) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return nil }
        let tinted = NSImage(size: image.size, flipped: false) { rect in
            image.draw(in: rect)
            tint.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        return tinted
    }
}
