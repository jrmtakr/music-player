import Foundation
import UIKit

/// A timestamped, on-device log of what MuseJRM is doing behind the scenes — playlist imports,
/// song identification, shuffle picks, lyrics timing and background keep-alive — so a bug can be
/// diagnosed from one exported file instead of the user having to take notes.
///
/// Thread-safe, cheap (appends a line to a file on a background queue), and capped in size:
/// when the log passes ~4 MB the oldest half is dropped. Nothing leaves the phone unless the user
/// exports it from Settings.
enum DebugLog {
    enum Category: String {
        case app = "APP"
        case importer = "IMPORT"
        case songID = "SONGID"
        case listen = "LISTEN"
        case lyrics = "LYRICS"
        case shuffle = "SHUFFLE"
        case background = "BACKGROUND"
        case browser = "BROWSER"
    }

    static let enabledDefaultsKey = "musicplayer.debugLog.enabled"
    private static let maxBytes = 4 * 1024 * 1024

    static var isEnabled: Bool {
        (UserDefaults.standard.object(forKey: enabledDefaultsKey) as? Bool) ?? true
    }

    private static let queue = DispatchQueue(label: "com.personal.musicplayer.debuglog", qos: .utility)

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("musejrm-debug.log")
    }

    /// Adds one line, e.g. `2026-11-28 16:35:02.120 [IMPORT] Track failed: …`.
    static func log(_ category: Category, _ message: @autoclosure () -> String) {
        guard isEnabled else { return }
        let text = message()
        let stamp = Date()
        queue.async {
            let line = "\(formatter.string(from: stamp)) [\(category.rawValue)] \(text)\n"
            guard let data = line.data(using: .utf8) else { return }
            let url = fileURL
            if let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            } else {
                try? data.write(to: url, options: .atomic)
            }
            trimIfNeeded(url)
        }
    }

    private static func trimIfNeeded(_ url: URL) {
        guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize), size > maxBytes,
              let data = try? Data(contentsOf: url) else { return }
        let keep = data.suffix(maxBytes / 2)
        // Start at a line boundary.
        if let newline = keep.firstIndex(of: 0x0A) {
            try? Data(keep[(newline + 1)...]).write(to: url, options: .atomic)
        } else {
            try? Data(keep).write(to: url, options: .atomic)
        }
    }

    /// Writes a shareable copy with a device/app header at the top. Returns its URL.
    static func exportFile() -> URL? {
        queue.sync {
            let info = Bundle.main.infoDictionary
            let version = info?["CFBundleShortVersionString"] as? String ?? "?"
            let build = info?["CFBundleVersion"] as? String ?? "?"
            let header = """
            MuseJRM debug log
            Exported: \(formatter.string(from: Date()))
            App: \(version) (\(build))
            iOS: \(UIDevice.current.systemVersion) • \(UIDevice.current.model)
            Time zone: \(TimeZone.current.identifier)
            ----------------------------------------

            """
            let body = (try? Data(contentsOf: fileURL)) ?? Data()
            let stamp = DateFormatter()
            stamp.locale = Locale(identifier: "en_US_POSIX")
            stamp.dateFormat = "yyyy-MM-dd_HH-mm"
            let out = FileManager.default.temporaryDirectory
                .appendingPathComponent("MuseJRM-debug-\(stamp.string(from: Date())).txt")
            var data = Data(header.utf8)
            data.append(body)
            do {
                try data.write(to: out, options: .atomic)
                return out
            } catch {
                return nil
            }
        }
    }

    static func clear() {
        queue.async {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }

    static var currentSizeDescription: String {
        let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
    }
}
