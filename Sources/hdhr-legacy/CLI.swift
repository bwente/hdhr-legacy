// SPDX-License-Identifier: LGPL-2.1-or-later
import Foundation
import HDHRDevice
import HDHRRegistration
import HDHRScan

@main
struct CLI {
    static let version = "0.2.1"

    static let usage = """
    hdhr-legacy: scan and register channel lineups for legacy HDHomeRun tuners

    USAGE
      hdhr-legacy discover
      hdhr-legacy info     <device>
      hdhr-legacy status   <device>
      hdhr-legacy scan     <device> [--tuner N] [--source antenna|cable] [--out FILE] [--raw FILE] [--force]
      hdhr-legacy parse    <scan.txt> [--device-id ID] [--out FILE]
      hdhr-legacy list     <lineup.json>
      hdhr-legacy review   <lineup.json> [--out FILE]
      hdhr-legacy payload  <lineup.json> [--exclude 65.4,52.2] [--pretty]
      hdhr-legacy register <device> --lineup FILE [--exclude LIST] [--dry-run] [--ip ADDR] [--content-type json|none|TYPE]
      hdhr-legacy verify   <device>
      hdhr-legacy --version

    <device> is a device ID (e.g. 1234ABCD) or IP address.

    OPTIONS
      --tuner N          Tuner to scan (default: first idle tuner)
      --source S         antenna (us-bcast) or cable (us-cable); sets the tuner channel map if different
      --out FILE         Lineup JSON output (scan default: lineup-<ID>.json)
      --raw FILE         Also save the raw scan transcript
      --force            Scan a tuner even if it appears to be in use
      --exclude LIST     Comma-separated virtual channels to leave out of the registration
                         (or use `review` to tick channels interactively)
      --dry-run          Show exactly what would be sent, but send nothing
      --ip ADDR          Tuner address to try if network discovery gets no reply
                         (lineups from a scan remember it automatically)
      -v                 Verbose: log hdhomerun_config commands and replies

    PRIVACY
      Only `register` sends data off your network, and only after you type REGISTER.
      DeviceAuth tokens are redacted from all output and files.
    """

    static func main() async {
        let argv = Array(CommandLine.arguments.dropFirst())
        guard let command = argv.first, !["help", "-h", "--help"].contains(command) else {
            print(usage)
            return
        }
        if ["--version", "version"].contains(command) {
            print("hdhr-legacy \(version)")
            return
        }
        do {
            let args = try Arguments(Array(argv.dropFirst()))
            if args.flags.contains("help") { print(usage); return }
            let cli = try CLI(verbose: args.flags.contains("verbose"))
            switch command {
            case "discover": try await cli.discover()
            case "info": try await cli.info(args)
            case "status": try await cli.status(args)
            case "scan": try await cli.scan(args)
            case "parse": try cli.parse(args)
            case "list": try cli.list(args)
            case "review": try cli.review(args)
            case "payload": try cli.payload(args)
            case "register": try await cli.register(args)
            case "verify": try await cli.verify(args)
            default: throw CLIError.usage("unknown command '\(command)'")
            }
        } catch is CancellationError {
            Out.err("Cancelled.")
            exit(130)
        } catch {
            Out.err("error: \(error)")
            exit(1)
        }
    }

    let verbose: Bool
    let config: HDHomeRunConfig?

    init(verbose: Bool) throws {
        self.verbose = verbose
        // Offline commands work without hdhomerun_config installed.
        var logger: (@Sendable (String) -> Void)?
        if verbose {
            logger = { (message: String) in Out.err("  │ " + message.trimmingCharacters(in: .newlines)) }
        }
        self.config = try? HDHomeRunConfig(log: logger)
    }

    func requireConfig() throws -> HDHomeRunConfig {
        guard let config else { throw DeviceError.toolNotFound }
        return config
    }

    // MARK: - discover / info / status

    func discover() async throws {
        let config = try requireConfig()
        let devices = try config.discover()
        guard !devices.isEmpty else { throw DeviceError.noDevicesFound }
        for d in devices {
            let j = try? await DeviceHTTP.discoverJSON(ip: d.ipAddress)
            let model = j?.modelNumber ?? (try? config.get(d.deviceID, "/sys/hwmodel")) ?? "?"
            let legacy = j.map { $0.isLegacy ? "legacy" : "modern" } ?? "unknown"
            print("\(d.deviceID)  \(d.ipAddress)  \(model)  \(legacy)  \(j?.tunerCount.map { "\($0) tuners" } ?? "")")
        }
    }

    func info(_ args: Arguments) async throws {
        let config = try requireConfig()
        let device = try config.resolve(try args.positional(0, "device"))
        let info = try await config.info(device)
        let d = info.discover
        print("""
        Device ID:      \(info.deviceID)
        IP address:     \(info.ipAddress)
        Name:           \(d?.friendlyName ?? "-")
        Model:          \(info.hardwareModel ?? d?.modelNumber ?? "-") (\(info.model))
        Firmware:       \(info.firmwareVersion)
        Tuners:         \(info.tunerCount)
        Legacy:         \(d.map { $0.isLegacy ? "yes (lineup stored in SiliconDust cloud)" : "no" } ?? "unknown")
        Lineup URL:     \(d?.lineupURL.map { Redact.deviceAuth($0, token: d?.deviceAuth) } ?? "-")
        """)
        if let features = info.features {
            print("Features:\n" + features.split(separator: "\n").map { "  " + $0 }.joined(separator: "\n"))
        }
        print("Tuners:")
        for t in 0..<info.tunerCount { printTuner(try config.tunerAvailability(info.deviceID, tuner: t)) }
    }

    func status(_ args: Arguments) async throws {
        let config = try requireConfig()
        let device = try config.resolve(try args.positional(0, "device"))
        let count = (try? await DeviceHTTP.discoverJSON(ip: device.ipAddress))?.tunerCount ?? 2
        for t in 0..<count { printTuner(try config.tunerAvailability(device.deviceID, tuner: t)) }
    }

    func printTuner(_ a: TunerAvailability) {
        print("  tuner\(a.tuner): \(a.summary)  [\(a.status.raw)]")
    }

    // MARK: - scan

    func scan(_ args: Arguments) async throws {
        let config = try requireConfig()
        let device = try config.resolve(try args.positional(0, "device"))
        let info = try await config.info(device)
        let id = info.deviceID

        // Pick a tuner without disturbing other clients.
        let tuner: Int
        if let requested = try args.int("tuner") {
            guard (0..<info.tunerCount).contains(requested) else { throw DeviceError.invalidTuner(requested) }
            let a = try config.tunerAvailability(id, tuner: requested)
            if a.isBusy && !args.flags.contains("force") {
                throw DeviceError.tunerBusy(tuner: requested, reason: a.busyReason ?? "busy")
            }
            tuner = requested
        } else {
            let all = try (0..<info.tunerCount).map { try config.tunerAvailability(id, tuner: $0) }
            if let idle = all.first(where: { !$0.isBusy }) {
                tuner = idle.tuner
            } else if args.flags.contains("force") {
                tuner = 0
            } else {
                throw CLIError.failure("All tuners are in use: " + all.map { "tuner\($0.tuner) \($0.busyReason ?? "")" }.joined(separator: "; ") + ". Pass --force to take one over.")
            }
        }

        // Signal source -> channel map.
        if let source = args.options["source"] {
            let wanted: String
            switch source.lowercased() {
            case "antenna", "ota", "us-bcast": wanted = "us-bcast"
            case "cable", "us-cable": wanted = "us-cable"
            default: throw CLIError.usage("--source must be antenna or cable")
            }
            if let features = info.features, !features.contains(wanted) {
                throw CLIError.failure("This device does not support channel map \(wanted).")
            }
            let current = try config.channelMap(id, tuner: tuner)
            if current != wanted {
                Out.err("Setting tuner\(tuner) channel map: \(current) → \(wanted)")
                try config.setChannelMap(id, tuner: tuner, wanted)
            }
        }
        let map = try config.channelMap(id, tuner: tuner)
        Out.err("Scanning \(id) (\(info.hardwareModel ?? info.model)) tuner\(tuner), channel map \(map). Press Ctrl-C to cancel.")

        // Ctrl-C cancels the scan task; hdhomerun_config releases the tuner lock on SIGINT.
        let progress = ScanProgress()
        let scanTask = Task {
            try await config.scan(id, tuner: tuner) { line, event in
                if verbose { Out.err("  │ " + line) }
                progress.handle(event)
            }
        }
        signal(SIGINT, SIG_IGN)
        let sigint = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
        sigint.setEventHandler { scanTask.cancel() }
        sigint.resume()
        defer { sigint.cancel(); signal(SIGINT, SIG_DFL) }

        // Leave the tuner as we found it (untuned), on success or cancel, unless someone else
        // has started using it in the meantime.
        func resetTuner() {
            if let after = try? config.tunerAvailability(id, tuner: tuner), !after.isBusy {
                try? config.set(id, "/tuner\(tuner)/channel", "none")
            }
        }
        let raw: String, result: ScanResult
        do {
            (raw, result) = try await scanTask.value
        } catch {
            resetTuner()
            throw error
        }
        progress.finish()
        resetTuner()

        if let rawPath = args.options["raw"] {
            let url = try Out.write(Data(raw.utf8), to: rawPath)
            Out.err("Raw scan saved: \(url.path)")
        }
        try finishLineup(result: result, deviceID: id, model: info.hardwareModel, firmware: info.firmwareVersion,
                         tuner: tuner, deviceIP: device.ipAddress, outPath: args.options["out"] ?? "lineup-\(id).json")
    }

    func finishLineup(result: ScanResult, deviceID: String?, model: String?, firmware: String?, tuner: Int?,
                      deviceIP: String? = nil, outPath: String?) throws {
        let channels = ChannelBuilder.channels(from: result)
        print(Out.channelTable(channels))
        print("Frequencies scanned: \(result.frequencies.count), locked: \(result.lockedFrequencies.count)")
        if !result.warnings.isEmpty {
            Out.err("Warning: \(result.warnings.count) unrecognized line(s): " + result.warnings.prefix(3).joined(separator: " | "))
        }
        if channels.isEmpty {
            Out.err("""
            The tuner did not detect any channels.
            Check that the antenna cable is connected and the antenna is aimed, or try the other --source.
            """)
        }
        if let outPath {
            let doc = LineupDocument(deviceID: deviceID, model: model, firmware: firmware, tuner: tuner,
                                     scannedAt: Date(), channels: channels, deviceIP: deviceIP)
            let url = try Out.write(try doc.encoded(), to: outPath)
            Out.err("Lineup saved: \(url.path)")
            Out.err("Choose channels with: hdhr-legacy review \(url.path)  (or edit \"enabled\" / use --exclude)")
        }
    }

    // MARK: - offline: parse / list / payload

    func parse(_ args: Arguments) throws {
        let path = try args.positional(0, "scan.txt")
        let text = try String(contentsOfFile: (path as NSString).expandingTildeInPath, encoding: .utf8)
        try finishLineup(result: ScanParser.parse(text), deviceID: args.options["device-id"]?.uppercased(),
                         model: nil, firmware: nil, tuner: nil, outPath: args.options["out"])
    }

    func loadLineup(_ path: String) throws -> LineupDocument {
        let data = try Data(contentsOf: URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
        let doc = try LineupDocument.decode(data)
        guard doc.format == LineupDocument.formatIdentifier else {
            throw CLIError.failure("\(path) is not an hdhr-legacy lineup file.")
        }
        return doc
    }

    func applyExclusions(_ args: Arguments, to channels: inout [Channel]) {
        let unmatched = ChannelBuilder.exclude(args.list("exclude"), from: &channels)
        if !unmatched.isEmpty { Out.err("Warning: --exclude matched nothing for: \(unmatched.joined(separator: ", "))") }
    }

    func list(_ args: Arguments) throws {
        let doc = try loadLineup(try args.positional(0, "lineup.json"))
        print("Device \(doc.deviceID ?? "?")  model \(doc.model ?? "?")  scanned \(doc.scannedAt.map { "\($0)" } ?? "?")")
        print(Out.channelTable(doc.channels))
    }

    func review(_ args: Arguments) throws {
        let path = try args.positional(0, "lineup.json")
        try Review.run(document: try loadLineup(path), path: path, outPath: args.options["out"])
    }

    func payload(_ args: Arguments) throws {
        let doc = try loadLineup(try args.positional(0, "lineup.json"))
        var channels = doc.channels
        applyExclusions(args, to: &channels)
        guard let id = args.options["device-id"] ?? doc.deviceID else {
            throw CLIError.usage("lineup has no device ID; pass --device-id")
        }
        let body = try LineupPayload.build(deviceID: id, channels: channels)
        if args.flags.contains("pretty"), let pretty = prettyJSON(body) {
            print(pretty)
        } else {
            print(body)
        }
        Out.err("\(LineupPayload.entries(from: channels).count) channels, \(body.utf8.count) bytes")
    }

    func prettyJSON(_ s: String) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: Data(s.utf8)),
              let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .withoutEscapingSlashes])
        else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: - register / verify (network)

    func register(_ args: Arguments) async throws {
        let config = try requireConfig()
        guard let lineupPath = args.options["lineup"] else { throw CLIError.usage("register needs --lineup FILE") }
        let doc = try loadLineup(lineupPath)
        let device = try config.resolve(try args.positional(0, "device"),
                                        fallbackIP: args.options["ip"] ?? doc.deviceIP)

        if let docID = doc.deviceID, docID.caseInsensitiveCompare(device.deviceID) != .orderedSame {
            throw CLIError.failure("Lineup was scanned on \(docID) but the target device is \(device.deviceID). Rescan on the target device.")
        }

        // Always read DeviceAuth fresh; it may rotate.
        let discover = try await DeviceHTTP.discoverJSON(ip: device.ipAddress)
        guard discover.deviceID?.caseInsensitiveCompare(device.deviceID) == .orderedSame else {
            throw CLIError.failure("discover.json at \(device.ipAddress) reports a different device ID.")
        }
        guard discover.isLegacy else {
            throw CLIError.failure("\(device.deviceID) is not a legacy tuner; it manages its own lineup and does not need registration.")
        }
        guard let auth = discover.deviceAuth, !auth.isEmpty else {
            throw CLIError.failure("The device did not provide a DeviceAuth token in discover.json.")
        }

        var channels = doc.channels
        applyExclusions(args, to: &channels)
        let body = try LineupPayload.build(deviceID: device.deviceID, channels: channels)
        let contentType: String? = switch args.options["content-type"] ?? "json" {
        case "json": "application/json"
        case "none": nil
        case let other: other
        }
        var client = CloudClient(version: CLI.version)
        if let base = args.options["api-base"] {
            guard let url = URL(string: base) else { throw CLIError.usage("invalid --api-base") }
            client.apiBase = url
            Out.err("NOTE: using non-default API base \(base) (development only)")
        }
        let request = try client.syncRequest(deviceAuth: auth, payload: body, contentType: contentType)

        let count = LineupPayload.entries(from: channels).count
        print("""
        ── Registration request ─────────────────────────────────────────────
        Device:        \(device.deviceID) at \(device.ipAddress) (\(discover.modelNumber ?? "?"), firmware \(discover.firmwareVersion ?? "?"))
        Method:        POST
        URL:           \(Redact.deviceAuth(request.url?.absoluteString ?? "", token: auth))
        Headers:       \((request.allHTTPHeaderFields ?? [:]).sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: "; "))
        Channels:      \(count)
        Body (\(body.utf8.count) bytes):
        \(body)
        ─────────────────────────────────────────────────────────────────────
        The URL carries this tuner's DeviceAuth token (shown redacted above).
        Nothing else about you or your computer is included.
        """)

        if args.flags.contains("dry-run") {
            print("Dry run: nothing was sent.")
            return
        }

        print("Send this lineup to SiliconDust (\(client.apiBase.host ?? "?"))? Type REGISTER to confirm: ", terminator: "")
        fflush(stdout)
        guard let answer = readLine(), answer.trimmingCharacters(in: .whitespaces) == "REGISTER" else {
            print("Not confirmed. Nothing was sent.")
            return
        }

        let response = try await client.send(request)
        let responseText = Redact.deviceAuth(response.bodyText, token: auth)
        print("""
        ── Response ─────────────────────────────────────────────────────────
        HTTP \(response.statusCode)
        \(response.headers.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: "\n"))

        \(responseText.isEmpty ? "(empty body)" : responseText)
        ─────────────────────────────────────────────────────────────────────
        """)

        // Keep a redacted record for diagnostics.
        let record: [String: Any] = [
            "sentAt": ISO8601DateFormatter().string(from: Date()),
            "deviceID": device.deviceID,
            "url": Redact.deviceAuth(request.url?.absoluteString ?? "", token: auth),
            "headers": request.allHTTPHeaderFields ?? [:],
            "body": body,
            "responseStatus": response.statusCode,
            "responseHeaders": response.headers,
            "responseBody": responseText,
        ]
        if let data = try? JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys]),
           let url = try? Out.write(data, to: "registration-\(device.deviceID)-\(Out.timestamp()).json") {
            Out.err("Redacted record saved: \(url.path)")
        }

        if response.isSuccess && args.options["api-base"] != nil {
            print("Request accepted by the development endpoint; skipping cloud verification.")
        } else if response.isSuccess {
            print("The server accepted the request. Checking the cloud lineup…")
            try await verify(device: device)
        } else {
            throw CLIError.failure("Registration was not accepted (HTTP \(response.statusCode)).")
        }
    }

    func verify(_ args: Arguments) async throws {
        let config = try requireConfig()
        try await verify(device: try config.resolve(try args.positional(0, "device")))
    }

    func verify(device: DiscoveredDevice) async throws {
        let discover = try await DeviceHTTP.discoverJSON(ip: device.ipAddress)
        guard let lineupURL = discover.lineupURL else {
            throw CLIError.failure("discover.json has no LineupURL; this device serves its lineup locally.")
        }
        let response = try await CloudClient(version: CLI.version).fetchLineup(lineupURL: lineupURL)
        print("GET \(Redact.deviceAuth(lineupURL, token: discover.deviceAuth)) → HTTP \(response.statusCode)")
        let summary = CloudLineupSummary(body: response.body)
        if summary.isNull {
            print("Cloud lineup: EMPTY (null). The official HDHomeRun app will show no channels.")
        } else if let n = summary.entryCount {
            print("Cloud lineup: \(n) entries")
            for s in summary.sampleEntries { print("  " + Redact.deviceAuth(s, token: discover.deviceAuth)) }
            if n > summary.sampleEntries.count { print("  …") }
        } else {
            print("Cloud lineup (unrecognized shape):\n" + Redact.deviceAuth(String(response.bodyText.prefix(2000)), token: discover.deviceAuth))
        }
    }
}

/// Prints one progress line per scanned frequency to stderr.
final class ScanProgress: @unchecked Sendable {
    private let lock = NSLock()
    private var current: ScanFrequency?
    private var programs = 0
    private var scanned = 0
    private var found = 0

    func handle(_ event: ScanEvent?) {
        lock.lock(); defer { lock.unlock() }
        switch event {
        case .scanning(let frequency, let entries):
            flush()
            current = ScanFrequency(frequency: frequency, channelEntries: entries)
            programs = 0
            scanned += 1
        case .lock(let block):
            current = block
        case .program:
            programs += 1
            found += 1
        default:
            break
        }
    }

    func finish() {
        lock.lock(); defer { lock.unlock() }
        flush()
        Out.err("Scan complete: \(scanned) frequencies, \(found) programs.")
    }

    private func flush() {
        guard let c = current else { return }
        let rf = c.physicalChannel.map { "RF \($0)" } ?? "    "
        let line: String
        if c.isLocked {
            line = "  \(Out.pad(rf, 6)) \(Out.pad(Out.mhz(c.frequency), 6, right: true)) MHz  \(c.lock ?? "") ss=\(c.signalStrength ?? 0) snq=\(c.signalQuality ?? 0) seq=\(c.symbolQuality ?? 0)  \(programs) program(s)"
        } else {
            line = "  \(Out.pad(rf, 6)) \(Out.pad(Out.mhz(c.frequency), 6, right: true)) MHz  no lock"
        }
        Out.err(line)
        current = nil
    }
}
