import Foundation

enum Bytes {
    /// 小文件别显示成 "0 KB"
    static func string(_ value: Int64) -> String {
        if value < 1024 { return "\(max(value, 0)) B" }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        formatter.zeroPadsFractionDigits = false
        return formatter.string(fromByteCount: value)
    }
}
