// SPDX-License-Identifier: LGPL-2.1-or-later
import Foundation
import HDHRScan

enum Out {
    static func err(_ s: String) {
        FileHandle.standardError.write(Data((s + "\n").utf8))
    }

    static func pad(_ s: String, _ n: Int, right: Bool = false) -> String {
        let t = s.count > n ? String(s.prefix(n - 1)) + "…" : s
        let spaces = String(repeating: " ", count: max(0, n - t.count))
        return right ? spaces + t : t + spaces
    }

    static func mhz(_ hz: Int) -> String {
        String(format: "%.1f", Double(hz) / 1_000_000)
    }

    static func channelTable(_ channels: [Channel]) -> String {
        var lines: [String] = []
        lines.append([
            pad("On", 3), pad("Virtual", 8), pad("Name", 10), pad("RF", 3, right: true),
            pad("MHz", 6, right: true), pad("Prog", 5, right: true), pad("TSID", 7, right: true),
            pad("SS", 4, right: true), pad("SNQ", 4, right: true), pad("SEQ", 4, right: true), " Note",
        ].joined(separator: " "))
        for c in channels {
            lines.append([
                pad(c.enabled ? "✓" : "–", 3),
                pad(c.virtualChannel.isEmpty ? "-" : c.virtualChannel, 8),
                pad(c.stationName.isEmpty ? "-" : c.stationName, 10),
                pad(c.physicalChannel.map(String.init) ?? "?", 3, right: true),
                pad(mhz(c.frequency), 6, right: true),
                pad(String(c.programNumber), 5, right: true),
                pad(c.transportStreamID.map { String(format: "0x%04X", $0) } ?? "-", 7, right: true),
                pad(c.signalStrength.map(String.init) ?? "-", 4, right: true),
                pad(c.signalQuality.map(String.init) ?? "-", 4, right: true),
                pad(c.symbolQuality.map(String.init) ?? "-", 4, right: true),
                " " + (c.note ?? ""),
            ].joined(separator: " "))
        }
        let enabled = channels.filter(\.enabled).count
        lines.append("\(channels.count) channels, \(enabled) enabled for registration")
        return lines.joined(separator: "\n")
    }

    static func write(_ data: Data, to path: String) throws -> URL {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        try data.write(to: url, options: .atomic)
        return url
    }

    static func timestamp() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: Date())
    }
}
