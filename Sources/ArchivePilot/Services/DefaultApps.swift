import AppKit
import CoreServices
import Foundation
import UniformTypeIdentifiers

/// 把自己设成压缩包的默认打开方式。
/// 从外部进程调 LaunchServices 在 macOS 26 上会被静默忽略，只有 app 自己调 NSWorkspace 才生效。
enum DefaultApps {
    static let typeIdentifiers = [
        "org.7-zip.7-zip-archive",
        "public.zip-archive",
        "com.rarlab.rar-archive",
        "public.tar-archive",
        "org.gnu.gnu-zip-archive",
        "org.tukaani.xz-archive",
        "public.bzip2-archive"
    ]

    struct Result {
        var succeeded: [String] = []
        var failed: [String] = []
    }

    static func currentHandlers() -> [(id: String, handler: String)] {
        typeIdentifiers.map { id in
            let handler = LSCopyDefaultRoleHandlerForContentType(id as CFString, .all)?
                .takeRetainedValue() as? String ?? "-"
            return (id, handler)
        }
    }

    @discardableResult
    static func apply(appURL: URL = Bundle.main.bundleURL) -> Result {
        var result = Result()
        for id in typeIdentifiers {
            let type = UTType(id) ?? UTType(importedAs: id)
            NSWorkspace.shared.setDefaultApplication(at: appURL, toOpen: type)
            let applied = (NSWorkspace.shared.urlForApplication(toOpen: type)?.standardizedFileURL.path
                == appURL.standardizedFileURL.path)
            if applied {
                result.succeeded.append(id)
            } else {
                result.failed.append(id)
            }
        }
        return result
    }

    static func summary() -> String {
        let handlers = currentHandlers()
        let mine = handlers.filter { $0.handler == Bundle.main.bundleIdentifier }
        return "\(mine.count)/\(handlers.count) 个格式已指向 ArchivePilot"
    }
}
