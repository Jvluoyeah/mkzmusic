import Cocoa
import Darwin
import FlutterMacOS

/// Manages process-level `NO_PROXY` / `no_proxy` overrides so libmpv / FFmpeg
/// bypasses environment HTTP proxies for NetEase domains while leaving GitHub
/// update sources untouched. Keep suffixes in sync with
/// `lib/common/netease_network.dart`.
enum DirectNeteaseNetwork {
  private static let suffixes = [
    "126.net", ".126.net", "163.com", ".163.com",
    "127.net", ".127.net", "netease.com", ".netease.com",
    "163yun.com", ".163yun.com", "126.com", ".126.com",
    "163.cn", ".163.cn", "163jiasu.com", ".163jiasu.com",
    "166cdn.com", ".166cdn.com", "ydstatic.com", ".ydstatic.com",
  ]

  private static var captured = false
  private static var originalUpper: String?
  private static var originalLower: String?

  private static func readEnv(_ name: String) -> String? {
    guard let raw = getenv(name) else { return nil }
    return String(cString: raw)
  }

  static func setBypass(_ enabled: Bool) {
    if !captured {
      originalUpper = readEnv("NO_PROXY")
      originalLower = readEnv("no_proxy")
      captured = true
    }

    if !enabled {
      if let upper = originalUpper {
        setenv("NO_PROXY", upper, 1)
      } else {
        unsetenv("NO_PROXY")
      }
      if let lower = originalLower {
        setenv("no_proxy", lower, 1)
      } else {
        unsetenv("no_proxy")
      }
      return
    }

    var current = originalUpper ?? originalLower ?? ""
    var existing = Set(
      current
        .split(separator: ",")
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        .filter { !$0.isEmpty }
    )

    for entry in suffixes where !existing.contains(entry) {
      if !current.isEmpty && !current.hasSuffix(",") {
        current.append(",")
      }
      current.append(entry)
      existing.insert(entry)
    }

    setenv("NO_PROXY", current, 1)
    setenv("no_proxy", current, 1)
  }
}

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationWillFinishLaunching(_ notification: Notification) {
    DirectNeteaseNetwork.setBypass(true)
    super.applicationWillFinishLaunching(notification)
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
