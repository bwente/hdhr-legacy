// SPDX-License-Identifier: LGPL-2.1-or-later
import Foundation
import Testing
@testable import HDHRScan

func fixture(_ name: String) throws -> String {
    let url = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("fixtures").appendingPathComponent(name)
    return try String(contentsOf: url, encoding: .utf8)
}

@Suite("Real HDHR3-US scan (anonymized sample)")
struct RealScanTests {
    let result: ScanResult

    init() throws {
        result = ScanParser.parse(try fixture("scan-sample-hdhr3.txt"))
    }

    @Test func countsFrequenciesLocksAndPrograms() {
        #expect(result.warnings.isEmpty)
        #expect(result.frequencies.count == 49) // us-bcast RF 2...51 minus RF 37 (radio astronomy, not in the map)
        #expect(result.lockedFrequencies.count == 13)
        #expect(result.lockedFrequencies.flatMap(\.programs).count == 68)
    }

    @Test func preservesPhysicalAndTransportDetails() throws {
        let rf47 = try #require(result.frequencies.first { $0.frequency == 671_000_000 })
        #expect(rf47.physicalChannel == 47)
        #expect(rf47.channelMap == "us-bcast")
        #expect(rf47.lock == "8vsb")
        #expect(rf47.transportStreamID == 0x58CF)
        #expect(rf47.signalStrength == 85)
        #expect(rf47.signalQuality == 75)
        #expect(rf47.symbolQuality == 100)
        #expect(rf47.programs.map(\.virtualChannel) == ["44.1", "44.2", "44.3", "5.4", "44.4"])
        #expect(rf47.programs[3].name == "Shop4.")
        #expect(rf47.programs[3].programNumber == 4)
    }

    @Test func unlockedFrequencyHasMetricsButNoPrograms() throws {
        let rf7 = try #require(result.frequencies.first { $0.frequency == 177_000_000 })
        #expect(!rf7.isLocked)
        #expect(rf7.signalStrength == 38)
        #expect(rf7.programs.isEmpty)
    }

    @Test func namesWithSpacesSurvive() {
        let names = result.lockedFrequencies.flatMap(\.programs).map(\.name)
        #expect(names.contains("Net F 32"))
        #expect(names.contains("Net J 10"))
    }

    @Test func buildsChannelsAllEnabled() {
        let channels = ChannelBuilder.channels(from: result)
        #expect(channels.count == 68)
        #expect(channels.filter { !$0.enabled }.isEmpty)
        #expect(channels.first?.virtualChannel == "4.1")
        #expect(channels.first?.stationName == "SA39")
    }
}

@Suite("Edge cases")
struct EdgeCaseTests {
    let result: ScanResult

    init() throws {
        result = ScanParser.parse(try fixture("scan-edge-cases.txt"))
    }

    @Test func multipleChannelMapEntriesAndOnid() throws {
        let cable = try #require(result.frequencies.first { $0.frequency == 183_000_000 })
        #expect(cable.channelEntries == [
            ChannelMapEntry(channelMap: "us-cable", number: 8),
            ChannelMapEntry(channelMap: "us-hrc", number: 8),
        ])
        #expect(cable.lock == "qam256")
        #expect(cable.transportStreamID == 0x1A2B)
        #expect(cable.originalNetworkID == 1)
    }

    @Test func programVariants() throws {
        let p = try #require(result.frequencies.first { $0.frequency == 183_000_000 }).programs
        #expect(p.count == 7)
        #expect(p[0].virtualChannel == "" && p[0].name == "" && p[0].kind == .normal)
        #expect(p[1].virtualChannel == "7" && p[1].virtualMajor == 7 && p[1].virtualMinor == 0)
        #expect(p[1].name == "Single Major")
        #expect(p[2].name == "Name With  Spaces")
        #expect(p[3].kind == .encrypted && p[3].name == "Locked")
        #expect(p[4].kind == .control && p[4].name == "")
        #expect(p[5].kind == .noData && p[5].name == "Pending")
        #expect(p[6].virtualChannel == "12.4" && p[6].name == "")
    }

    @Test func unrecognizedLinesBecomeWarnings() {
        #expect(result.warnings == ["some unexpected line"])
    }

    @Test func trailingScanWithoutLock() throws {
        let last = try #require(result.frequencies.last)
        #expect(last.frequency == 611_000_000)
        #expect(last.lock == nil)
        #expect(!last.isLocked)
    }

    @Test func defaultEnablementRules() {
        let channels = ChannelBuilder.channels(from: result)
        func ch(_ freq: Int, _ prog: Int) -> Channel? {
            channels.first { $0.frequency == freq && $0.programNumber == prog }
        }
        #expect(ch(183_000_000, 1)?.note == "no virtual channel")
        #expect(ch(183_000_000, 2)?.enabled == true)
        #expect(ch(183_000_000, 4)?.note == "encrypted")
        #expect(ch(183_000_000, 5)?.note == "control stream")
        #expect(ch(183_000_000, 6)?.note == "no data received")
        #expect(ch(183_000_000, 7)?.note == "no station name")
        // Duplicate 9.1: RF36 has better snq (70 vs 55) so it wins.
        #expect(ch(605_000_000, 1)?.enabled == true)
        #expect(ch(599_000_000, 1)?.enabled == false)
        #expect(ch(599_000_000, 1)?.note == "duplicate of 9.1 on RF 36")
    }

    @Test func userExclusion() {
        var channels = ChannelBuilder.channels(from: result)
        let unmatched = ChannelBuilder.exclude(["7", "99.9"], from: &channels)
        #expect(unmatched == ["99.9"])
        #expect(channels.first { $0.virtualChannel == "7" }?.enabled == false)
    }

    @Test func handlesCRLFAndBlankLines() {
        let text = "SCANNING: 599000000 (us-bcast:35)\r\nLOCK: 8vsb (ss=1 snq=2 seq=3)\r\n\r\nPROGRAM 1: 9.1 Alpha\r\n"
        let r = ScanParser.parse(text)
        #expect(r.warnings.isEmpty)
        #expect(r.frequencies.first?.programs.first?.name == "Alpha")
    }

    @Test func linesBeforeFirstScanAreWarnings() {
        let r = ScanParser.parse("PROGRAM 1: 9.1 Alpha\n")
        #expect(r.frequencies.isEmpty)
        #expect(r.warnings.count == 1)
    }
}

@Suite("Lineup document")
struct LineupDocumentTests {
    @Test func roundTrips() throws {
        let channels = ChannelBuilder.channels(from: ScanParser.parse(try fixture("scan-edge-cases.txt")))
        let doc = LineupDocument(
            deviceID: "1234ABCD", model: "HDHR3-US", firmware: "20261212", tuner: 0,
            scannedAt: Date(timeIntervalSince1970: 1_800_000_000), channels: channels
        )
        let decoded = try LineupDocument.decode(try doc.encoded())
        #expect(decoded.channels == channels)
        #expect(decoded.format == LineupDocument.formatIdentifier)
        #expect(decoded.deviceID == "1234ABCD")
    }
}

@Suite struct LineupDeviceIPTests {
    @Test func deviceIPRoundTripsAndIsOptional() throws {
        let doc = LineupDocument(deviceID: "1234ABCD", model: nil, firmware: nil, tuner: 0, scannedAt: nil,
                                 channels: [], deviceIP: "192.0.2.10")
        let decoded = try JSONDecoder().decode(LineupDocument.self, from: try doc.encoded())
        #expect(decoded.deviceIP == "192.0.2.10")
        let old = #"{"format":"hdhr-legacy-lineup","version":1,"deviceID":"1234ABCD","channels":[]}"#
        let legacy = try JSONDecoder().decode(LineupDocument.self, from: Data(old.utf8))
        #expect(legacy.deviceIP == nil)
    }
}
