// SPDX-License-Identifier: LGPL-2.1-or-later
import Foundation
import HDHRScan

/// Builds the lineup body that HDHomeRun Setup for Windows uploads for legacy tuners.
///
/// Field names and fragment layout follow the string literals recovered from
/// `hdhomerun_setup.exe` (see docs/protocol.md §3.2):
///
///     {"DeviceID":"1234ABCD","Lineup":[{"VctNumber":"9.1","VctName":"Alpha",
///      "TransportStreamID":2748,"Modulation":"8vsb","Frequency":599000000,"ProgramNumber":1}]}
///
/// The Windows tool concatenates strings; this builder produces identical compact output
/// but JSON-escapes station names.
public enum LineupPayload {
    public struct Entry: Equatable, Sendable {
        public var vctNumber: String
        public var vctName: String
        public var transportStreamID: Int?
        public var originalNetworkID: Int?
        public var modulation: String
        public var frequency: Int
        public var programNumber: Int
    }

    public enum BuildError: Error, CustomStringConvertible, Equatable {
        case invalidDeviceID(String)
        case noChannels

        public var description: String {
            switch self {
            case .invalidDeviceID(let id): "Device ID \"\(id)\" is not 8 hexadecimal digits."
            case .noChannels: "No enabled channels to register."
            }
        }
    }

    /// Enabled channels only, in lineup order.
    public static func entries(from channels: [Channel]) -> [Entry] {
        channels.filter(\.enabled).map {
            Entry(
                vctNumber: $0.virtualChannel, vctName: $0.stationName,
                transportStreamID: $0.transportStreamID, originalNetworkID: $0.originalNetworkID,
                modulation: $0.modulation, frequency: $0.frequency, programNumber: $0.programNumber
            )
        }
    }

    public static func build(deviceID: String, channels: [Channel]) throws -> String {
        let id = deviceID.uppercased()
        guard id.count == 8, id.allSatisfy(\.isHexDigit) else { throw BuildError.invalidDeviceID(deviceID) }
        let items = entries(from: channels)
        guard !items.isEmpty else { throw BuildError.noChannels }

        var s = "{\"DeviceID\":\"\(id)\",\"Lineup\":["
        for (i, e) in items.enumerated() {
            if i > 0 { s += "," }
            s += "{\"VctNumber\":\"\(escape(e.vctNumber))\",\"VctName\":\"\(escape(e.vctName))\""
            if let tsid = e.transportStreamID { s += ",\"TransportStreamID\":\(tsid)" }
            if let onid = e.originalNetworkID { s += ",\"OriginalNetworkID\":\(onid)" }
            s += ",\"Modulation\":\"\(escape(e.modulation))\",\"Frequency\":\(e.frequency),\"ProgramNumber\":\(e.programNumber)"
            s += "}"
        }
        s += "]}"
        return s
    }

    /// Minimal JSON string escaping.
    static func escape(_ s: String) -> String {
        var out = ""
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case _ where scalar.value < 0x20:
                out += String(format: "\\u%04x", scalar.value)
            default:
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }
}
