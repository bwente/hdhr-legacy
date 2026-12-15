// SPDX-License-Identifier: LGPL-2.1-or-later
import Foundation
import Testing
@testable import HDHRScan

@Suite("Channel checklist")
struct LineupChecklistTests {
    func sample(_ n: Int = 10) -> [Channel] {
        (1...n).map { i in
            Channel(virtualChannel: "\(i).1", stationName: "SA\(i)", physicalChannel: 20 + i,
                    channelMap: "us-bcast", frequency: 500_000_000 + i * 6_000_000, programNumber: 1,
                    modulation: "8vsb", transportStreamID: i, originalNetworkID: nil,
                    signalStrength: 80, signalQuality: 70, symbolQuality: 100,
                    kind: .normal, enabled: true, note: nil)
        }
    }

    @Test func movesAndClampsCursor() {
        var c = LineupChecklist(channels: sample(), visibleRows: 4)
        c.handle(.up)
        #expect(c.cursor == 0)
        for _ in 0..<20 { c.handle(.down) }
        #expect(c.cursor == 9)
        c.handle(.home)
        #expect(c.cursor == 0)
        c.handle(.end)
        #expect(c.cursor == 9)
        c.handle(.pageUp)
        #expect(c.cursor == 5)
    }

    @Test func scrollsToKeepCursorVisible() {
        var c = LineupChecklist(channels: sample(), visibleRows: 4)
        #expect(c.visibleRange == 0..<4)
        for _ in 0..<5 { c.handle(.down) }
        #expect(c.cursor == 5)
        #expect(c.visibleRange == 2..<6)
        c.handle(.end)
        #expect(c.visibleRange == 6..<10)
        c.handle(.home)
        #expect(c.visibleRange == 0..<4)
        c.visibleRows = 100
        #expect(c.visibleRange == 0..<10)
    }

    @Test func toggleRecordsUserExclusionAndTracksChanges() {
        var c = LineupChecklist(channels: sample(3))
        #expect(!c.hasChanges)
        c.handle(.down)
        c.handle(.toggle)
        #expect(c.channels[1].enabled == false)
        #expect(c.channels[1].note == "excluded by user")
        #expect(c.enabledCount == 2)
        #expect(c.hasChanges)
        c.handle(.toggle)
        #expect(c.channels[1].enabled)
        #expect(c.channels[1].note == nil)
        #expect(!c.hasChanges)
    }

    @Test func enablingKeepsAutomaticWarnings() {
        var channels = sample(2)
        channels[0].enabled = false
        channels[0].note = "encrypted"
        var c = LineupChecklist(channels: channels)
        c.handle(.toggle)
        #expect(c.channels[0].enabled)
        #expect(c.channels[0].note == "encrypted")
        c.handle(.toggle)
        #expect(c.channels[0].note == "encrypted")
    }

    @Test func allAndNone() {
        var c = LineupChecklist(channels: sample(5))
        c.handle(.disableAll)
        #expect(c.enabledCount == 0)
        c.handle(.enableAll)
        #expect(c.enabledCount == 5)
        #expect(c.channels.compactMap(\.note).isEmpty)
    }

    @Test func outcomes() {
        var c = LineupChecklist(channels: sample(2))
        #expect(c.handle(.down) == .continue)
        #expect(c.handle(.save) == .save)
        #expect(c.handle(.quit) == .quit)
        var empty = LineupChecklist(channels: [])
        #expect(empty.handle(.toggle) == .continue)
        #expect(empty.handle(.quit) == .quit)
    }
}
