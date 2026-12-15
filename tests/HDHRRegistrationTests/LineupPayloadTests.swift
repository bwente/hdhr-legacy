// SPDX-License-Identifier: LGPL-2.1-or-later
import Foundation
import Testing
import HDHRScan
@testable import HDHRRegistration

func channel(_ v: String, _ name: String, freq: Int = 599_000_000, prog: Int = 1, tsid: Int? = 0x0ABC,
             onid: Int? = nil, mod: String = "8vsb", enabled: Bool = true) -> Channel {
    Channel(virtualChannel: v, stationName: name, physicalChannel: 35, channelMap: "us-bcast",
            frequency: freq, programNumber: prog, modulation: mod, transportStreamID: tsid,
            originalNetworkID: onid, signalStrength: 85, signalQuality: 77, symbolQuality: 100,
            kind: .normal, enabled: enabled, note: nil)
}

@Suite struct LineupPayloadTests {
    @Test func matchesWindowsFormatExactly() throws {
        let payload = try LineupPayload.build(deviceID: "1234abcd", channels: [
            channel("9.1", "Alpha", prog: 1),
            channel("9.2", "Beta", prog: 2),
        ])
        #expect(payload == #"{"DeviceID":"1234ABCD","Lineup":[{"VctNumber":"9.1","VctName":"Alpha","TransportStreamID":2748,"Modulation":"8vsb","Frequency":599000000,"ProgramNumber":1},{"VctNumber":"9.2","VctName":"Beta","TransportStreamID":2748,"Modulation":"8vsb","Frequency":599000000,"ProgramNumber":2}]}"#)
    }

    @Test func omitsOptionalFieldsAndDisabledChannels() throws {
        let payload = try LineupPayload.build(deviceID: "1234ABCD", channels: [
            channel("7", "NoTSID", tsid: nil),
            channel("8.1", "Off", enabled: false),
            channel("5.1", "DVB", tsid: 1, onid: 2, mod: "qam256"),
        ])
        #expect(payload == #"{"DeviceID":"1234ABCD","Lineup":[{"VctNumber":"7","VctName":"NoTSID","Modulation":"8vsb","Frequency":599000000,"ProgramNumber":1},{"VctNumber":"5.1","VctName":"DVB","TransportStreamID":1,"OriginalNetworkID":2,"Modulation":"qam256","Frequency":599000000,"ProgramNumber":1}]}"#)
    }

    @Test func escapesNamesAndStaysValidJSON() throws {
        let payload = try LineupPayload.build(deviceID: "1234ABCD", channels: [channel("9.9", "A \"B\" \\ C\u{1}")])
        #expect(payload.contains(#""VctName":"A \"B\" \\ C\u0001""#))
        let parsed = try JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any]
        let lineup = parsed?["Lineup"] as? [[String: Any]]
        #expect(lineup?.first?["VctName"] as? String == "A \"B\" \\ C\u{1}")
        #expect(lineup?.first?["ProgramNumber"] as? Int == 1)
    }

    @Test func rejectsBadInput() {
        #expect(throws: LineupPayload.BuildError.invalidDeviceID("12345")) {
            try LineupPayload.build(deviceID: "12345", channels: [channel("9.1", "X")])
        }
        #expect(throws: LineupPayload.BuildError.noChannels) {
            try LineupPayload.build(deviceID: "1234ABCD", channels: [channel("9.1", "X", enabled: false)])
        }
    }

    @Test func realScanProducesValidPayload() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("fixtures/scan-sample-hdhr3.txt")
        let channels = ChannelBuilder.channels(from: ScanParser.parse(try String(contentsOf: url, encoding: .utf8)))
        let payload = try LineupPayload.build(deviceID: "1234ABCD", channels: channels)
        let parsed = try JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any]
        #expect((parsed?["Lineup"] as? [Any])?.count == 68)
        #expect(!payload.contains("DeviceAuth"))
    }
}

@Suite struct CloudClientTests {
    @Test func syncURLAndRequest() throws {
        let client = CloudClient()
        let request = try client.syncRequest(deviceAuth: "abc_DEF-123", payload: "{}")
        #expect(request.url?.absoluteString == "https://api.hdhomerun.com/device/sync?LegacyChannelScan=1&DeviceAuth=abc_DEF-123")
        #expect(request.httpMethod == "POST")
        #expect(request.httpBody == Data("{}".utf8))
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let noType = try client.syncRequest(deviceAuth: "x", payload: "{}", contentType: nil)
        #expect(noType.value(forHTTPHeaderField: "Content-Type") == nil)
        let versioned = try CloudClient(version: "9.8.7").syncRequest(deviceAuth: "x", payload: "{}")
        #expect(versioned.value(forHTTPHeaderField: "User-Agent") == "hdhr-legacy-setup/9.8.7 (macOS; open source)")
    }

    @Test func redaction() {
        let token = "eUUtZF8TTEoV7MKW"
        #expect(Redact.deviceAuth("https://api.hdhomerun.com/api/lineup?DeviceAuth=\(token)", token: token)
                == "https://api.hdhomerun.com/api/lineup?DeviceAuth=REDACTED")
        #expect(Redact.deviceAuth(#"{"DeviceAuth":"zzz","X":1}"#, token: nil) == #"{"DeviceAuth":"REDACTED","X":1}"#)
        #expect(Redact.deviceAuth("plain \(token) text", token: token) == "plain REDACTED text")
        #expect(Redact.deviceAuth("/device/sync?DeviceAuth=abc&x=1", token: nil) == "/device/sync?DeviceAuth=REDACTED&x=1")
    }

    @Test func lineupSummary() {
        #expect(CloudLineupSummary(body: Data("null".utf8)).isNull)
        let s = CloudLineupSummary(body: Data(#"[{"GuideNumber":"9.1"},{"GuideNumber":"9.2"}]"#.utf8))
        #expect(!s.isNull)
        #expect(s.entryCount == 2)
        #expect(s.sampleEntries.first == #"{"GuideNumber":"9.1"}"#)
    }
}
