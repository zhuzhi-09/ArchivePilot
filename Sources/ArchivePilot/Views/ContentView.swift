import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @ObservedObject var store: ArchiveStore
    @State private var isDropTargeted = false

    var body: some View {
        Group {
            if store.info == nil {
                WelcomeView(store: store, isDropTargeted: isDropTargeted)
            } else {
                VStack(spacing: 0) {
                    HSplitView {
                        sidebar
                            .frame(minWidth: 300, idealWidth: 430, maxWidth: 720)
                        detail
                            .frame(minWidth: 320)
                    }
                    Divider()
                    statusBar
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(dropHighlight)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: handleDrop)
        .alert(
            store.alert?.title ?? "",
            isPresented: Binding(
                get: { store.alert != nil },
                set: { if !$0 { store.alert = nil } }
            ),
            presenting: store.alert
        ) { payload in
            if let url = payload.revealURL {
                Button("在 Finder 中显示") {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                    store.alert = nil
                }
            }
            Button("好") { store.alert = nil }
        } message: { payload in
            Text(payload.message)
        }
    }

    // MARK: - 左栏

    private var sidebar: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.archiveTitle)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(store.archiveSubtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    if store.isLoading {
                        ProgressView().controlSize(.small)
                    }
                }

                HStack(spacing: 6) {
                    Button {
                        store.presentOpenPanel()
                    } label: {
                        Label("打开", systemImage: "folder")
                    }

                    Button {
                        store.extractSelection()
                    } label: {
                        Label("解压所选", systemImage: "arrow.down.doc")
                    }
                    .disabled(store.selection == nil)

                    Button {
                        store.extractAll()
                    } label: {
                        Label("全部", systemImage: "arrow.down.circle")
                    }
                    .disabled(store.info == nil)
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
                .labelStyle(.titleAndIcon)

                searchField
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider()

            FileTreeView(
                roots: store.roots,
                token: store.loadToken,
                flatMode: !store.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                selection: Binding(
                    get: { store.selection },
                    set: { store.select($0) }
                ),
                onOpen: { node in store.open(node: node) },
                onExtract: { _ in store.extractSelection() }
            )
        }
    }

    private var searchField: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("在包内搜索", text: $store.query)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
            if !store.query.isEmpty {
                Button {
                    store.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: .textBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
        )
    }

    // MARK: - 右栏

    private var detail: some View {
        VStack(spacing: 0) {
            detailHeader
            Divider()
            previewBody
        }
    }

    @ViewBuilder
    private var detailHeader: some View {
        if let node = store.selection {
            VStack(alignment: .leading, spacing: 3) {
                Text(node.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 8) {
                    if node.isDirectory {
                        Text("文件夹 · \(node.fileCount) 个文件 · \(byteString(node.totalSize))")
                    } else if let entry = node.entry {
                        Text(byteString(entry.size))
                        if let date = entry.modified {
                            Text(dateText(date))
                        }
                        if !entry.crc.isEmpty {
                            Text("CRC \(entry.crc)")
                        }
                        if entry.encrypted {
                            Text("🔒 加密")
                        }
                    }
                    Spacer()
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack {
                Text("未选择文件")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
    }

    @ViewBuilder
    private var previewBody: some View {
        switch store.previewState {
        case .empty:
            placeholder(icon: "square.dashed", text: "选中左侧的文件即可预览\n不用解压，也不用打开别的 App")
        case let .loading(size):
            VStack(spacing: 12) {
                ProgressView()
                Text("正在从压缩包里解出…")
                    .font(.system(size: 12))
                Text(byteString(size))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case let .ready(url):
            VStack(spacing: 0) {
                PreviewPane(url: url)
                Divider()
                HStack(spacing: 10) {
                    Button("用默认程序打开") { NSWorkspace.shared.open(url) }
                    Button("在 Finder 中显示") {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                    Spacer()
                    Text("已缓存到临时目录")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
                .controlSize(.small)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        case let .message(text):
            placeholder(icon: "eye.slash", text: text)
        }
    }

    private func placeholder(icon: String, text: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 34, weight: .thin))
                .foregroundStyle(.tertiary)
            Text(text)
                .font(.system(size: 12))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    // MARK: - 底部状态栏

    private var statusBar: some View {
        HStack(spacing: 8) {
            Text(store.statusSummary)
            Spacer()
            if let error = store.loadError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .lineLimit(1)
            } else {
                Text("7zz 引擎")
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .frame(height: 26)
        .background(Color(nsColor: .underPageBackgroundColor))
    }

    // MARK: - 拖放

    private var dropHighlight: some View {
        RoundedRectangle(cornerRadius: 0)
            .strokeBorder(Color.accentColor, lineWidth: isDropTargeted ? 3 : 0)
            .allowsHitTesting(false)
            .animation(.easeOut(duration: 0.12), value: isDropTargeted)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: {
            $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        }) else { return false }

        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            var resolved: URL?
            if let data = item as? Data {
                resolved = URL(dataRepresentation: data, relativeTo: nil)
            } else if let url = item as? URL {
                resolved = url
            }
            guard let url = resolved else { return }
            Task { @MainActor in
                await store.open(url: url)
            }
        }
        return true
    }

    private func byteString(_ value: Int64) -> String {
        Bytes.string(value)
    }

    private func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }
}

// MARK: - 空状态

struct WelcomeView: View {
    @ObservedObject var store: ArchiveStore
    var isDropTargeted: Bool

    var body: some View {
        VStack(spacing: 18) {
            Spacer()

            Image(systemName: "archivebox")
                .font(.system(size: 64, weight: .ultraLight))
                .foregroundStyle(isDropTargeted ? Color.accentColor : Color.secondary)

            VStack(spacing: 6) {
                Text("ArchivePilot")
                    .font(.system(size: 22, weight: .semibold))
                Text("不解压就能看包里的东西")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }

            Button {
                store.presentOpenPanel()
            } label: {
                Text("打开压缩包…")
                    .frame(width: 150)
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)

            Text("7z · zip · rar · tar · gz · xz · bz2 · iso · dmg —— 把压缩包拖进窗口也行")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)

            if let error = store.loadError {
                Text(error)
                    .font(.system(size: 12))
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(
                    isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.25),
                    style: StrokeStyle(lineWidth: 2, dash: [8, 6])
                )
                .padding(28)
                .allowsHitTesting(false)
        )
    }
}
