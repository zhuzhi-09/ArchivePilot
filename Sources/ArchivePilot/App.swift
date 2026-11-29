import AppKit
import SwiftUI

/// 让 AppDelegate / 命令行参数都能触达同一个 store
enum AppRouter {
    static weak var store: ArchiveStore?

    @MainActor
    static func setAsDefaultHandler() {
        let result = DefaultApps.apply()
        let alert = NSAlert()
        if result.failed.isEmpty {
            alert.messageText = "已设为默认压缩软件"
            alert.informativeText = "7z / zip / rar / tar / gz / xz / bz2 双击都会用 ArchivePilot 打开。"
        } else {
            alert.messageText = "部分格式没能设置"
            alert.informativeText = "成功 \(result.succeeded.count) 个，失败 \(result.failed.count) 个：\n"
                + result.failed.joined(separator: "\n")
                + "\n\n可以在 Finder 里选中文件 → 显示简介 → 打开方式 手动指定。"
        }
        alert.addButton(withTitle: "好")
        alert.runModal()
    }
}

@main
struct ArchivePilotApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = ArchiveStore()

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
                .frame(minWidth: 880, minHeight: 540)
                .task { await handleLaunchArguments() }
        }
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("打开压缩包…") { store.presentOpenPanel() }
                    .keyboardShortcut("o", modifiers: .command)
            }
            CommandGroup(after: .appInfo) {
                Button("设为默认压缩软件") {
                    AppRouter.setAsDefaultHandler()
                }
            }
            CommandGroup(after: .saveItem) {
                Button("解压所选…") { store.extractSelection() }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                Button("全部解压…") { store.extractAll() }
                    .keyboardShortcut("e", modifiers: [.command, .option])
            }
        }
    }

    private func handleLaunchArguments() async {
        AppRouter.store = store
        let arguments = Array(CommandLine.arguments.dropFirst())
        guard let path = arguments.first(where: { !$0.hasPrefix("-") }) else { return }
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        await store.open(url: url)

        // 调试用: --select <包内路径> 打开后自动选中
        if let index = arguments.firstIndex(of: "--select"), index + 1 < arguments.count {
            store.selectNode(path: arguments[index + 1])
        }
        if let index = arguments.firstIndex(of: "--search"), index + 1 < arguments.count {
            store.query = arguments[index + 1]
        }
        if arguments.contains("--set-default") {
            let result = DefaultApps.apply()
            FileHandle.standardError.write(
                Data("set-default: ok=\(result.succeeded.count) failed=\(result.failed.count)\n".utf8)
            )
        }
        if let index = arguments.firstIndex(of: "--extract-to"), index + 1 < arguments.count {
            let destination = URL(fileURLWithPath: arguments[index + 1])
            await store.extractAll(to: destination)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        Task { @MainActor in
            await AppRouter.store?.open(url: url)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
