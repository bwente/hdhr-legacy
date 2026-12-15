// SPDX-License-Identifier: LGPL-2.1-or-later
import Foundation
import Testing
@testable import HDHRDevice

@Suite struct ConfigOutputTests {
    @Test func parsesDiscoverAndDedupes() {
        let text = """
        hdhomerun device 1234ABCD found at 192.0.2.10
        hdhomerun device 1234abcd found at 192.0.2.10
        hdhomerun device 10ABCDEF found at 10.0.0.5
        No devices found
        """
        #expect(ConfigOutput.parseDiscover(text) == [
            DiscoveredDevice(deviceID: "1234ABCD", ipAddress: "192.0.2.10"),
            DiscoveredDevice(deviceID: "10ABCDEF", ipAddress: "10.0.0.5"),
        ])
        #expect(ConfigOutput.parseDiscover("No devices found\n").isEmpty)
    }

    @Test func parsesIdleTunerStatus() {
        let s = ConfigOutput.parseTunerStatus("ch=none lock=none ss=0 snq=0 seq=0 bps=0 pps=0\n")
        #expect(s.channel == "none")
        #expect(!s.isTuned)
    }

    @Test func parsesActiveTunerStatus() {
        let s = ConfigOutput.parseTunerStatus("ch=8vsb:599000000 lock=8vsb ss=85 snq=77 seq=100 bps=19394080 pps=1800")
        #expect(s.isTuned)
        #expect(s.lock == "8vsb")
        #expect(s.signalStrength == 85 && s.signalQuality == 77 && s.symbolQuality == 100)
        #expect(s.bitsPerSecond == 19_394_080)
    }

    @Test func busyDetection() {
        let idle = ConfigOutput.parseTunerStatus("ch=none lock=none ss=0 snq=0 seq=0 bps=0 pps=0")
        #expect(!TunerAvailability(tuner: 0, status: idle, lockkey: "none", target: "none").isBusy)
        let locked = TunerAvailability(tuner: 0, status: idle, lockkey: "192.0.2.50", target: "none")
        #expect(locked.isBusy)
        #expect(locked.busyReason == "locked by another client (192.0.2.50)")
        let streaming = TunerAvailability(tuner: 1, status: idle, lockkey: "none", target: "udp://192.0.2.50:5000")
        #expect(streaming.busyReason == "streaming to udp://192.0.2.50:5000")
        // A finished scan leaves the tuner tuned with no lock key or target: not busy.
        let leftover = ConfigOutput.parseTunerStatus("ch=auto:57000000 lock=none ss=100 snq=0 seq=0 bps=0 pps=0")
        let stale = TunerAvailability(tuner: 0, status: leftover, lockkey: "none", target: "none")
        #expect(!stale.isBusy)
        #expect(stale.summary == "idle (left tuned to auto:57000000)")
        let flowing = ConfigOutput.parseTunerStatus("ch=8vsb:599000000 lock=8vsb ss=85 snq=77 seq=100 bps=19394080 pps=1800")
        #expect(TunerAvailability(tuner: 0, status: flowing, lockkey: "none", target: "none").isBusy)
    }

    @Test func deviceErrors() {
        #expect(ConfigOutput.deviceErrorMessage("ERROR: unknown getset variable\n") == "unknown getset variable")
        #expect(ConfigOutput.deviceErrorMessage("hdhomerun3_atsc") == nil)
    }

    @Test func scanExitClassification() {
        // Normal completion exits 1 with empty stderr (libhdhomerun main() quirk).
        #expect(ConfigOutput.scanFailure(status: 1, stderr: "", device: "1234ABCD", tuner: 1) == nil)
        #expect(ConfigOutput.scanFailure(status: 1, stderr: "failed to lock tuner\nERROR: resource locked by 192.0.2.50\n", device: "1234ABCD", tuner: 1)
                == .tunerBusy(tuner: 1, reason: "failed to lock tuner ERROR: resource locked by 192.0.2.50"))
        #expect(ConfigOutput.scanFailure(status: 1, stderr: "invalid tuner number\n", device: "1234ABCD", tuner: 5) == .invalidTuner(5))
        #expect(ConfigOutput.scanFailure(status: 1, stderr: "unable to connect to device\n", device: "1234ABCD", tuner: 0) == .unreachable("1234ABCD"))
        #expect(ConfigOutput.scanFailure(status: 1, stderr: "communication error sending request to hdhomerun device\n", device: "X", tuner: 0)
                == .toolFailed(command: "X scan /tuner0", status: 1, output: "communication error sending request to hdhomerun device"))
    }

    @Test func deviceIDDetection() {
        #expect(ConfigOutput.isDeviceID("1234ABCD"))
        #expect(!ConfigOutput.isDeviceID("192.0.2.10"))
    }

    @Test func decodesDiscoverJSONFixture() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("fixtures/discover-HDHR3-US.json")
        let d = try JSONDecoder().decode(DiscoverJSON.self, from: Data(contentsOf: url))
        #expect(d.isLegacy)
        #expect(d.deviceID == "1234ABCD")
        #expect(d.modelNumber == "HDHR3-US")
        #expect(d.tunerCount == 2)
        #expect(d.lineupURL?.hasPrefix("https://api.hdhomerun.com/api/lineup?DeviceAuth=") == true)
    }
}

@Suite struct DeviceMatchingTests {
    @Test func matchesByIDOrIP() {
        let d = DiscoveredDevice(deviceID: "1234ABCD", ipAddress: "192.0.2.10")
        #expect(d.matches("1234abcd"))
        #expect(d.matches("192.0.2.10"))
        #expect(!d.matches("1234ABCE"))
        #expect(!d.matches("192.0.2.1"))
    }
}
