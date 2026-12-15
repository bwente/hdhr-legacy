// SPDX-License-Identifier: LGPL-2.1-or-later
import Foundation

public struct DiscoveredDevice: Hashable, Sendable, Codable {
    public var deviceID: String
    public var ipAddress: String

    public init(deviceID: String, ipAddress: String) {
        self.deviceID = deviceID
        self.ipAddress = ipAddress
    }

    /// True if `idOrIP` names this device by ID (any case) or by IP address.
    public func matches(_ idOrIP: String) -> Bool {
        deviceID.caseInsensitiveCompare(idOrIP) == .orderedSame || ipAddress == idOrIP
    }
}

/// `/tunerN/status`, e.g. `ch=8vsb:599000000 lock=8vsb ss=85 snq=77 seq=100 bps=19394080 pps=0`.
public struct TunerStatus: Hashable, Sendable, Codable {
    public var channel: String
    public var lock: String
    public var signalStrength: Int
    public var signalQuality: Int
    public var symbolQuality: Int
    public var bitsPerSecond: Int
    public var packetsPerSecond: Int
    public var raw: String

    public var isTuned: Bool { channel != "none" }
}

/// Snapshot of whether a tuner can be used without disturbing another client.
public struct TunerAvailability: Hashable, Sendable, Codable {
    public var tuner: Int
    public var status: TunerStatus
    public var lockkey: String
    public var target: String

    /// A tuner is busy if another client holds its lock key, it has a stream target, or data
    /// is flowing. Being tuned alone is not "busy": a finished scan leaves the tuner on its last
    /// frequency with no lock key and no target (observed on HDHR3-US, 2026-12-14).
    public var isBusy: Bool { lockkey != "none" || target != "none" || status.bitsPerSecond > 0 }

    public var busyReason: String? {
        if lockkey != "none" { return "locked by another client (\(lockkey))" }
        if target != "none" { return "streaming to \(target)" }
        if status.bitsPerSecond > 0 { return "receiving data on \(status.channel)" }
        return nil
    }

    /// Short human-readable state.
    public var summary: String {
        if let reason = busyReason { return "BUSY: \(reason)" }
        return status.isTuned ? "idle (left tuned to \(status.channel))" : "idle"
    }
}

/// `http://<ip>/discover.json` on HDHomeRun devices.
public struct DiscoverJSON: Codable, Sendable, Hashable {
    public var friendlyName: String?
    public var modelNumber: String?
    public var legacy: Int?
    public var firmwareName: String?
    public var firmwareVersion: String?
    public var deviceID: String?
    public var deviceAuth: String?
    public var tunerCount: Int?
    public var baseURL: String?
    public var lineupURL: String?

    enum CodingKeys: String, CodingKey {
        case friendlyName = "FriendlyName", modelNumber = "ModelNumber", legacy = "Legacy"
        case firmwareName = "FirmwareName", firmwareVersion = "FirmwareVersion", deviceID = "DeviceID"
        case deviceAuth = "DeviceAuth", tunerCount = "TunerCount", baseURL = "BaseURL"
        case lineupURL = "LineupURL"
    }

    public var isLegacy: Bool { (legacy ?? 0) != 0 }
}

public struct DeviceInfo: Sendable, Codable, Hashable {
    public var deviceID: String
    public var ipAddress: String
    public var model: String
    public var hardwareModel: String?
    public var firmwareVersion: String
    public var features: String?
    public var discover: DiscoverJSON?

    public var tunerCount: Int { discover?.tunerCount ?? 2 }
}

public enum DeviceError: Error, CustomStringConvertible, Equatable {
    case toolNotFound
    case noDevicesFound
    case deviceNotFound(String)
    case unreachable(String)
    case deviceError(command: String, message: String)
    case toolFailed(command: String, status: Int32, output: String)
    case tunerBusy(tuner: Int, reason: String)
    case invalidTuner(Int)
    case http(String)

    public var description: String {
        switch self {
        case .toolNotFound:
            "hdhomerun_config was not found. Install it with: brew install libhdhomerun"
        case .noDevicesFound:
            "No HDHomeRun devices were found on the network. Check that the tuner is powered and on the same subnet."
        case .deviceNotFound(let id):
            "Device \(id) was not found on the network."
        case .unreachable(let id):
            "Unable to connect to device \(id). Check its network connection."
        case .deviceError(let command, let message):
            "The device rejected `\(command)`: \(message)"
        case .toolFailed(let command, let status, let output):
            "`hdhomerun_config \(command)` failed (exit \(status)): \(output)"
        case .tunerBusy(let tuner, let reason):
            "Tuner \(tuner) is in use (\(reason)). Stop the other app, choose another tuner, or pass --force to take it over."
        case .invalidTuner(let n):
            "Tuner \(n) does not exist on this device."
        case .http(let message):
            "Device HTTP request failed: \(message)"
        }
    }
}
