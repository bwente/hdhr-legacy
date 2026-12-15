// SPDX-License-Identifier: LGPL-2.1-or-later
import Foundation

/// One `PROGRAM` line from a channel scan.
public struct ScanProgram: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case normal
        case control
        case encrypted
        case noData = "no-data"
    }

    public var programNumber: Int
    /// Virtual channel exactly as reported, e.g. "9.1" or "9". Empty if absent or "0".
    public var virtualChannel: String
    public var virtualMajor: Int
    public var virtualMinor: Int
    public var name: String
    public var kind: Kind
    /// The text after "PROGRAM ", preserved for diagnostics.
    public var raw: String

    public init(
        programNumber: Int, virtualChannel: String, virtualMajor: Int, virtualMinor: Int,
        name: String, kind: Kind, raw: String
    ) {
        self.programNumber = programNumber
        self.virtualChannel = virtualChannel
        self.virtualMajor = virtualMajor
        self.virtualMinor = virtualMinor
        self.name = name
        self.kind = kind
        self.raw = raw
    }
}

/// A channel-map entry that maps to a scanned frequency, e.g. `us-bcast:35`.
public struct ChannelMapEntry: Codable, Hashable, Sendable {
    public var channelMap: String
    public var number: Int
}

/// One `SCANNING:` block.
public struct ScanFrequency: Codable, Hashable, Sendable {
    public var frequency: Int
    public var channelEntries: [ChannelMapEntry]
    /// Lock/modulation string, e.g. "8vsb", "qam256" or "none". Nil if the block had no LOCK line.
    public var lock: String?
    public var signalStrength: Int?
    public var signalQuality: Int?
    public var symbolQuality: Int?
    public var transportStreamID: Int?
    public var originalNetworkID: Int?
    public var programs: [ScanProgram]

    public var isLocked: Bool { (lock ?? "none") != "none" }
    public var physicalChannel: Int? { channelEntries.first?.number }
    public var channelMap: String? { channelEntries.first?.channelMap }

    public init(frequency: Int, channelEntries: [ChannelMapEntry]) {
        self.frequency = frequency
        self.channelEntries = channelEntries
        self.programs = []
    }
}

/// A flattened, user-facing channel (one program on one frequency).
public struct Channel: Codable, Hashable, Sendable, Identifiable {
    public var id: String { "\(frequency)-\(programNumber)" }

    public var virtualChannel: String
    public var stationName: String
    public var physicalChannel: Int?
    public var channelMap: String?
    public var frequency: Int
    public var programNumber: Int
    public var modulation: String
    public var transportStreamID: Int?
    public var originalNetworkID: Int?
    public var signalStrength: Int?
    public var signalQuality: Int?
    public var symbolQuality: Int?
    public var kind: ScanProgram.Kind
    /// Whether the channel will be included in a registration payload.
    public var enabled: Bool
    /// Why a channel was disabled automatically (nil if enabled or disabled by the user).
    public var note: String?

    public init(
        virtualChannel: String, stationName: String, physicalChannel: Int?, channelMap: String?,
        frequency: Int, programNumber: Int, modulation: String, transportStreamID: Int?,
        originalNetworkID: Int?, signalStrength: Int?, signalQuality: Int?, symbolQuality: Int?,
        kind: ScanProgram.Kind, enabled: Bool, note: String?
    ) {
        self.virtualChannel = virtualChannel
        self.stationName = stationName
        self.physicalChannel = physicalChannel
        self.channelMap = channelMap
        self.frequency = frequency
        self.programNumber = programNumber
        self.modulation = modulation
        self.transportStreamID = transportStreamID
        self.originalNetworkID = originalNetworkID
        self.signalStrength = signalStrength
        self.signalQuality = signalQuality
        self.symbolQuality = symbolQuality
        self.kind = kind
        self.enabled = enabled
        self.note = note
    }
}

public struct ScanResult: Codable, Hashable, Sendable {
    public var frequencies: [ScanFrequency]
    /// Lines that could not be interpreted.
    public var warnings: [String]

    public var lockedFrequencies: [ScanFrequency] { frequencies.filter(\.isLocked) }

    public init(frequencies: [ScanFrequency] = [], warnings: [String] = []) {
        self.frequencies = frequencies
        self.warnings = warnings
    }
}

/// The on-disk lineup document exported by the CLI and app. Never contains DeviceAuth.
public struct LineupDocument: Codable, Sendable {
    public static let formatIdentifier = "hdhr-legacy-lineup"

    public var format: String
    public var version: Int
    public var deviceID: String?
    public var model: String?
    public var firmware: String?
    public var tuner: Int?
    public var scannedAt: Date?
    /// The tuner's LAN address at scan time, used when broadcast discovery gets no reply.
    /// Optional, so lineup files written before it existed still load.
    public var deviceIP: String?
    public var channels: [Channel]

    public init(
        deviceID: String?, model: String?, firmware: String?, tuner: Int?, scannedAt: Date?,
        channels: [Channel], deviceIP: String? = nil
    ) {
        self.deviceIP = deviceIP
        self.format = Self.formatIdentifier
        self.version = 1
        self.deviceID = deviceID
        self.model = model
        self.firmware = firmware
        self.tuner = tuner
        self.scannedAt = scannedAt
        self.channels = channels
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> LineupDocument {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(LineupDocument.self, from: data)
    }
}
