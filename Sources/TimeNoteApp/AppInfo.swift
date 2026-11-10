import Foundation

/// 应用版本号（唯一来源）。打包脚本和 iPhone 工程都从这里读取；更新请运行 python3 scripts/bump_version.py。
enum AppInfo {
    static let version = "1.3.0"
    static let displayVersion = "V\(version)"
}
