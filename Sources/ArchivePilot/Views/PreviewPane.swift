import Quartz
import SwiftUI

/// 用系统 Quick Look 渲染包内文件，预览能力（文本 / 图片 / PDF / Office / 音视频）等于 Finder。
struct PreviewPane: NSViewRepresentable {
    let url: URL?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        container.wantsLayer = true

        if let preview = QLPreviewView(frame: .zero, style: .normal) {
            preview.translatesAutoresizingMaskIntoConstraints = false
            preview.autostarts = true
            container.addSubview(preview)
            NSLayoutConstraint.activate([
                preview.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                preview.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                preview.topAnchor.constraint(equalTo: container.topAnchor),
                preview.bottomAnchor.constraint(equalTo: container.bottomAnchor)
            ])
            context.coordinator.preview = preview
        }
        return container
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard let preview = context.coordinator.preview else { return }
        let current = preview.previewItem as? URL
        if current != url {
            preview.previewItem = url as NSURL?
            preview.refreshPreviewItem()
        }
    }

    final class Coordinator {
        var preview: QLPreviewView?
    }
}
