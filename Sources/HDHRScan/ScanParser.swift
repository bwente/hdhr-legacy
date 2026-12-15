// SPDX-License-Identifier: LGPL-2.1-or-later
import Foundation

/// An event produced while consuming scan output line by line (for live progress).
public enum ScanEvent: Sendable, Equatable {
    case scanning(frequency: Int, channelEntries: [ChannelMapEntry])
    case lock(ScanFrequency)
    case transportStreamID(Int)
    case originalNetworkID(Int)
    case program(ScanProgram)
    case unrecognized(String)
}

/// Incremental parser for `hdhomerun_config <id> scan <tuner>` output.
///
/// Mirrors the formats printed by libhdhomerun's `cmd_scan` and the program string
/// interpretation in `hdhomerun_channelscan.c`.
public struct ScanParser: Sendable {
    public private(set) var result = ScanResult()

    public init() {}

    /// Parse a complete scan transcript.
    public static func parse(_ text: String) -> ScanResult {
        var parser = ScanParser()
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            parser.consume(line: String(line))
        }
        return parser.result
    }

    /// Consume one line. Returns the event it represents, or nil for blank lines.
    @discardableResult
    public mutating func consume(line rawLine: String) -> ScanEvent? {
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return nil }

        if let rest = line.dropPrefix("SCANNING:") {
            guard let block = Self.parseScanning(rest) else { return warn(line) }
            result.frequencies.append(block)
            return .scanning(frequency: block.frequency, channelEntries: block.channelEntries)
        }

        guard !result.frequencies.isEmpty else { return warn(line) }
        let index = result.frequencies.count - 1

        if let rest = line.dropPrefix("LOCK:") {
            guard let lock = Self.parseLock(rest) else { return warn(line) }
            result.frequencies[index].lock = lock.lock
            result.frequencies[index].signalStrength = lock.ss
            result.frequencies[index].signalQuality = lock.snq
            result.frequencies[index].symbolQuality = lock.seq
            return .lock(result.frequencies[index])
        }
        if let rest = line.dropPrefix("TSID:") {
            guard let value = Self.parseHex(rest) else { return warn(line) }
            result.frequencies[index].transportStreamID = value
            return .transportStreamID(value)
        }
        if let rest = line.dropPrefix("ONID:") {
            guard let value = Self.parseHex(rest) else { return warn(line) }
            result.frequencies[index].originalNetworkID = value
            return .originalNetworkID(value)
        }
        if let rest = line.dropPrefix("PROGRAM ") {
            guard let program = Self.parseProgram(String(rest)) else { return warn(line) }
            result.frequencies[index].programs.append(program)
            return .program(program)
        }
        return warn(line)
    }

    private mutating func warn(_ line: String) -> ScanEvent {
        result.warnings.append(line)
        return .unrecognized(line)
    }

    // MARK: - Line formats

    /// `599000000 (us-bcast:35)` or `183000000 (us-cable:8, us-hrc:8)` or `auto:123`.
    static func parseScanning(_ text: Substring) -> ScanFrequency? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let parts = trimmed.split(separator: " ", maxSplits: 1)
        guard let first = parts.first, let frequency = Int(first) else { return nil }
        var entries: [ChannelMapEntry] = []
        if parts.count == 2 {
            let inner = parts[1].trimmingCharacters(in: CharacterSet(charactersIn: "() "))
            for item in inner.split(separator: ",") {
                let pair = item.trimmingCharacters(in: .whitespaces).split(separator: ":")
                if pair.count == 2, let number = Int(pair[1]) {
                    entries.append(ChannelMapEntry(channelMap: String(pair[0]), number: number))
                }
            }
        }
        return ScanFrequency(frequency: frequency, channelEntries: entries)
    }

    /// `8vsb (ss=85 snq=77 seq=100)` or `none (ss=38 snq=0 seq=0)`.
    static func parseLock(_ text: Substring) -> (lock: String, ss: Int?, snq: Int?, seq: Int?)? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let lockToken = trimmed.split(separator: " ").first else { return nil }
        var values: [String: Int] = [:]
        if let open = trimmed.firstIndex(of: "("), let close = trimmed.lastIndex(of: ")"), open < close {
            for pair in trimmed[trimmed.index(after: open)..<close].split(separator: " ") {
                let kv = pair.split(separator: "=")
                if kv.count == 2, let v = Int(kv[1]) { values[String(kv[0])] = v }
            }
        }
        return (String(lockToken), values["ss"], values["snq"], values["seq"])
    }

    /// `0x0ABC`
    static func parseHex(_ text: Substring) -> Int? {
        var s = text.trimmingCharacters(in: .whitespaces)
        if s.lowercased().hasPrefix("0x") { s.removeFirst(2) }
        return Int(s, radix: 16)
    }

    /// `1: 9.1 Alpha`, `3: 0`, `4: 65.4 Shop4.`, `5: 12.2 Kids (encrypted)`.
    static func parseProgram(_ text: String) -> ScanProgram? {
        guard let colon = text.firstIndex(of: ":"),
              let number = Int(text[..<colon].trimmingCharacters(in: .whitespaces))
        else { return nil }

        let afterColon = text[text.index(after: colon)...].drop(while: { $0 == " " })
        let vToken = afterColon.prefix(while: { $0 != " " })
        var major = 0, minor = 0
        let vParts = vToken.split(separator: ".", omittingEmptySubsequences: false)
        if let m = vParts.first.flatMap({ Int($0) }) { major = m }
        if vParts.count > 1, let n = Int(vParts[1]) { minor = n }
        let virtualChannel = major == 0 ? "" : String(vToken)

        // Name: everything after the virtual channel token up to " (" (matches channelscan_extract_name).
        var name = ""
        let afterV = afterColon.dropFirst(vToken.count)
        if afterV.first == " " {
            let body = afterV.dropFirst()
            if let flag = body.range(of: " (") {
                name = String(body[..<flag.lowerBound])
            } else {
                name = String(body)
            }
        }
        // A name of the form "(encrypted)" with no station name.
        if name.hasPrefix("(") && name.hasSuffix(")") { name = "" }

        let kind: ScanProgram.Kind
        if text.contains("(control)") {
            kind = .control
        } else if text.contains("(encrypted)") {
            kind = .encrypted
        } else if text.contains("(no data)") {
            kind = .noData
        } else {
            kind = .normal
        }

        return ScanProgram(
            programNumber: number, virtualChannel: virtualChannel, virtualMajor: major,
            virtualMinor: minor, name: name, kind: kind, raw: text
        )
    }
}

extension String {
    fileprivate func dropPrefix(_ prefix: String) -> Substring? {
        hasPrefix(prefix) ? self[index(startIndex, offsetBy: prefix.count)...] : nil
    }
}
