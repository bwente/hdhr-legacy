// SPDX-License-Identifier: LGPL-2.1-or-later
import Foundation
import HDHRScan

/// Prototype hardware interface that drives the `hdhomerun_config` tool from libhdhomerun.
/// The finished app will replace this with direct libhdhomerun calls behind the same API.
public struct HDHomeRunConfig: Sendable {
    public let executable: URL
    /// Optional verbose log sink (commands and raw replies).
    public var log: (@Sendable (String) -> Void)?

    public init(executable: URL? = nil, log: (@Sendable (String) -> Void)? = nil) throws {
        if let executable {
            self.executable = executable
        } else if let found = Self.locate() {
            self.executable = found
        } else {
            throw DeviceError.toolNotFound
        }
        self.log = log
    }

    public static func locate() -> URL? {
        var candidates: [String] = []
        if let env = ProcessInfo.processInfo.environment["HDHOMERUN_CONFIG"] { candidates.append(env) }
        candidates += ["/opt/homebrew/bin/hdhomerun_config", "/usr/local/bin/hdhomerun_config"]
        for dir in (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":") {
            candidates.append("\(dir)/hdhomerun_config")
        }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }.map(URL.init(fileURLWithPath:))
    }

    // MARK: - Process execution

    struct Output {
        var status: Int32
        var stdout: String
        var stderr: String
    }

    func run(_ arguments: [String]) throws -> Output {
        log?("$ hdhomerun_config \(arguments.joined(separator: " "))")
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        try process.run()
        let stdoutData = out.fileHandleForReading.readDataToEndOfFile()
        let stderrData = err.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let result = Output(
            status: process.terminationStatus,
            stdout: String(decoding: stdoutData, as: UTF8.self),
            stderr: String(decoding: stderrData, as: UTF8.self)
        )
        log?(result.stdout + result.stderr)
        return result
    }

    // MARK: - Discovery

    /// Broadcast discovery. Retries because the first attempt sometimes misses devices.
    public func discover(attempts: Int = 3) throws -> [DiscoveredDevice] {
        var found: [DiscoveredDevice] = []
        for _ in 0..<max(1, attempts) {
            let output = try run(["discover"])
            for d in ConfigOutput.parseDiscover(output.stdout) where !found.contains(d) {
                found.append(d)
            }
            if !found.isEmpty { break }
        }
        return found
    }

    /// Resolve a device ID or IP address to a discovered device.
    ///
    /// Broadcast discovery occasionally gets no reply. When `fallbackIP` is given (the address
    /// recorded at scan time, or `--ip`), the device is asked directly at that address and is
    /// accepted only if it reports the requested device ID.
    public func resolve(_ idOrIP: String, fallbackIP: String? = nil) throws -> DiscoveredDevice {
        let devices = try discover()
        if let match = devices.first(where: { $0.matches(idOrIP) }) {
            return match
        }
        if let ip = fallbackIP, ConfigOutput.isDeviceID(idOrIP),
           let output = try? run(["discover", ip]),
           let d = ConfigOutput.parseDiscover(output.stdout).first(where: { $0.matches(idOrIP) }) {
            return d
        }
        // Discovery may be blocked across subnets; an IP can still be addressed directly.
        if !ConfigOutput.isDeviceID(idOrIP) {
            _ = try get(idOrIP, "/sys/model") // reachability check
            let output = try run(["discover", idOrIP])
            if let d = ConfigOutput.parseDiscover(output.stdout).first { return d }
        }
        if devices.isEmpty { throw DeviceError.noDevicesFound }
        throw DeviceError.deviceNotFound(idOrIP)
    }

    // MARK: - Get / set

    public func get(_ device: String, _ key: String) throws -> String {
        let output = try run([device, "get", key])
        let text = output.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        if let message = ConfigOutput.deviceErrorMessage(text) {
            throw DeviceError.deviceError(command: "get \(key)", message: message)
        }
        if output.status != 0 {
            let combined = (output.stdout + output.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
            if combined.contains("unable to connect") { throw DeviceError.unreachable(device) }
            throw DeviceError.toolFailed(command: "\(device) get \(key)", status: output.status, output: combined)
        }
        return text
    }

    public func set(_ device: String, _ key: String, _ value: String) throws {
        let output = try run([device, "set", key, value])
        if let message = ConfigOutput.deviceErrorMessage(output.stdout) {
            throw DeviceError.deviceError(command: "set \(key) \(value)", message: message)
        }
        if output.status != 0 {
            let combined = (output.stdout + output.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
            if combined.contains("unable to connect") { throw DeviceError.unreachable(device) }
            throw DeviceError.toolFailed(command: "\(device) set \(key)", status: output.status, output: combined)
        }
    }

    // MARK: - Device and tuner info

    public func info(_ device: DiscoveredDevice) async throws -> DeviceInfo {
        let id = device.deviceID
        let model = try get(id, "/sys/model")
        let version = try get(id, "/sys/version")
        let hwmodel = try? get(id, "/sys/hwmodel")
        let features = try? get(id, "/sys/features")
        let discover = try? await DeviceHTTP.discoverJSON(ip: device.ipAddress)
        return DeviceInfo(
            deviceID: id, ipAddress: device.ipAddress, model: model, hardwareModel: hwmodel,
            firmwareVersion: version, features: features, discover: discover
        )
    }

    public func tunerAvailability(_ device: String, tuner: Int) throws -> TunerAvailability {
        let status = ConfigOutput.parseTunerStatus(try get(device, "/tuner\(tuner)/status"))
        let lockkey = (try? get(device, "/tuner\(tuner)/lockkey")) ?? "none"
        let target = (try? get(device, "/tuner\(tuner)/target")) ?? "none"
        return TunerAvailability(tuner: tuner, status: status, lockkey: lockkey, target: target)
    }

    public func channelMap(_ device: String, tuner: Int) throws -> String {
        try get(device, "/tuner\(tuner)/channelmap")
    }

    public func setChannelMap(_ device: String, tuner: Int, _ map: String) throws {
        try set(device, "/tuner\(tuner)/channelmap", map)
    }

    // MARK: - Scanning

    /// Run a full channel scan on a tuner, streaming parsed events.
    ///
    /// Cancelling the calling task sends SIGINT to `hdhomerun_config`, which stops the scan
    /// and releases the tuner lock cleanly. Returns the complete raw transcript.
    public func scan(
        _ device: String,
        tuner: Int,
        onLine: @escaping @Sendable (String, ScanEvent?) -> Void
    ) async throws -> (raw: String, result: ScanResult) {
        log?("$ hdhomerun_config \(device) scan /tuner\(tuner)")
        let process = Process()
        process.executableURL = executable
        process.arguments = [device, "scan", "/tuner\(tuner)"]
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        try process.run()

        let box = ProcessBox(process)
        var raw = ""
        var parser = ScanParser()
        try await withTaskCancellationHandler {
            for try await line in out.fileHandleForReading.bytes.lines {
                raw += line + "\n"
                let event = parser.consume(line: line)
                onLine(line, event)
            }
        } onCancel: {
            box.interrupt()
        }
        process.waitUntilExit()
        let stderr = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if Task.isCancelled { throw CancellationError() }
        if let failure = ConfigOutput.scanFailure(status: process.terminationStatus, stderr: stderr, device: device, tuner: tuner) {
            throw failure
        }
        return (raw, parser.result)
    }
}

/// Lets the cancellation handler (which must be Sendable) signal the child process.
final class ProcessBox: @unchecked Sendable {
    private let process: Process
    init(_ process: Process) { self.process = process }
    func interrupt() { if process.isRunning { process.interrupt() } }
}
