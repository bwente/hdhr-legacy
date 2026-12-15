// SPDX-License-Identifier: LGPL-2.1-or-later
import Foundation

/// Converts a raw scan result into a reviewable channel lineup.
public enum ChannelBuilder {
    /// Flatten locked frequencies into channels and apply default enablement rules:
    /// - control, encrypted and no-data programs are disabled;
    /// - programs with no virtual channel or no name are disabled;
    /// - when the same virtual channel is received on several frequencies, only the one
    ///   with the best signal quality stays enabled (the others are kept for review).
    public static func channels(from result: ScanResult) -> [Channel] {
        var channels: [Channel] = []
        for block in result.lockedFrequencies {
            for program in block.programs {
                var note: String?
                switch program.kind {
                case .control: note = "control stream"
                case .encrypted: note = "encrypted"
                case .noData: note = "no data received"
                case .normal:
                    if program.virtualChannel.isEmpty { note = "no virtual channel" }
                    else if program.name.isEmpty { note = "no station name" }
                }
                channels.append(Channel(
                    virtualChannel: program.virtualChannel,
                    stationName: program.name,
                    physicalChannel: block.physicalChannel,
                    channelMap: block.channelMap,
                    frequency: block.frequency,
                    programNumber: program.programNumber,
                    modulation: block.lock ?? "",
                    transportStreamID: block.transportStreamID,
                    originalNetworkID: block.originalNetworkID,
                    signalStrength: block.signalStrength,
                    signalQuality: block.signalQuality,
                    symbolQuality: block.symbolQuality,
                    kind: program.kind,
                    enabled: note == nil,
                    note: note
                ))
            }
        }
        markDuplicates(&channels)
        return sorted(channels)
    }

    static func markDuplicates(_ channels: inout [Channel]) {
        let groups = Dictionary(grouping: channels.indices.filter { channels[$0].enabled }) {
            channels[$0].virtualChannel
        }
        for (_, indices) in groups where indices.count > 1 {
            let best = indices.max { a, b in
                let qa = (channels[a].signalQuality ?? 0, channels[a].symbolQuality ?? 0, channels[a].signalStrength ?? 0)
                let qb = (channels[b].signalQuality ?? 0, channels[b].symbolQuality ?? 0, channels[b].signalStrength ?? 0)
                return qa < qb
            }!
            for i in indices where i != best {
                channels[i].enabled = false
                channels[i].note = "duplicate of \(channels[i].virtualChannel) on RF \(channels[best].physicalChannel.map(String.init) ?? "?")"
            }
        }
    }

    /// Sort by virtual channel numerically (major, minor), then by frequency.
    public static func sorted(_ channels: [Channel]) -> [Channel] {
        channels.sorted { a, b in
            let ka = virtualKey(a.virtualChannel), kb = virtualKey(b.virtualChannel)
            if ka != kb { return ka.lexicographicallyPrecedes(kb) }
            return a.frequency < b.frequency
        }
    }

    static func virtualKey(_ v: String) -> [Int] {
        let parts = v.split(separator: ".").map { Int($0) ?? Int.max }
        return parts.isEmpty ? [Int.max] : parts
    }

    /// Apply a user exclusion list (virtual channel numbers, e.g. ["65.4", "52.2"]).
    /// Returns the virtual channels in the list that matched nothing.
    @discardableResult
    public static func exclude(_ virtualChannels: [String], from channels: inout [Channel]) -> [String] {
        var unmatched: [String] = []
        for v in virtualChannels {
            var matched = false
            for i in channels.indices where channels[i].virtualChannel == v {
                channels[i].enabled = false
                channels[i].note = "excluded by user"
                matched = true
            }
            if !matched { unmatched.append(v) }
        }
        return unmatched
    }
}
