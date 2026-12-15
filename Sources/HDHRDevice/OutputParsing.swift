// SPDX-License-Identifier: LGPL-2.1-or-later
import Foundation

/// Pure parsers for `hdhomerun_config` output (unit-tested separately from process I/O).
public enum ConfigOutput {
    /// Lines like `hdhomerun device 1234ABCD found at 192.0.2.10`.
    public static func parseDiscover(_ text: String) -> [DiscoveredDevice] {
        var devices: [DiscoveredDevice] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let words = line.split(separator: " ")
            guard let deviceIndex = words.firstIndex(of: "device"),
                  let atIndex = words.lastIndex(of: "at"),
                  deviceIndex + 1 < words.count, atIndex + 1 < words.count
            else { continue }
            let device = DiscoveredDevice(
                deviceID: String(words[deviceIndex + 1]).uppercased(),
                ipAddress: String(words[atIndex + 1])
            )
            if !devices.contains(device) { devices.append(device) }
        }
        return devices
    }

    /// `ch=none lock=none ss=0 snq=0 seq=0 bps=0 pps=0`
    public static func parseTunerStatus(_ text: String) -> TunerStatus {
        var values: [String: String] = [:]
        for pair in text.split(whereSeparator: \.isWhitespace) {
            let kv = pair.split(separator: "=", maxSplits: 1)
            if kv.count == 2 { values[String(kv[0])] = String(kv[1]) }
        }
        func int(_ key: String) -> Int { Int(values[key] ?? "") ?? 0 }
        return TunerStatus(
            channel: values["ch"] ?? "none",
            lock: values["lock"] ?? "none",
            signalStrength: int("ss"),
            signalQuality: int("snq"),
            symbolQuality: int("seq"),
            bitsPerSecond: int("bps"),
            packetsPerSecond: int("pps"),
            raw: text.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    /// Returns the error message if the device replied with `ERROR: ...`.
    public static func deviceErrorMessage(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("ERROR:") else { return nil }
        return trimmed.dropFirst("ERROR:".count).trimmingCharacters(in: .whitespaces)
    }

    /// Classify the end of `hdhomerun_config <id> scan <tuner>`.
    ///
    /// libhdhomerun quirk: a scan that completes normally makes `cmd_scan` return 0, and
    /// `main()` maps any value <= 0 to exit status 1. The exit status therefore cannot tell
    /// success from failure. Every failure path prints to stderr, so stderr decides.
    public static func scanFailure(status: Int32, stderr: String, device: String, tuner: Int) -> DeviceError? {
        let message = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        if message.isEmpty { return nil }
        if message.contains("failed to lock tuner") {
            return .tunerBusy(tuner: tuner, reason: message.replacingOccurrences(of: "\n", with: " "))
        }
        if message.contains("invalid tuner") { return .invalidTuner(tuner) }
        if message.contains("unable to connect") { return .unreachable(device) }
        return .toolFailed(command: "\(device) scan /tuner\(tuner)", status: status, output: message)
    }

    /// Device IDs are 8 hex digits; anything else (e.g. an IP address) is passed through as-is.
    public static func isDeviceID(_ s: String) -> Bool {
        s.count == 8 && s.allSatisfy(\.isHexDigit)
    }
}
