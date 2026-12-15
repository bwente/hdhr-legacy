// SPDX-License-Identifier: LGPL-2.1-or-later
import Foundation

/// Pure state for the interactive channel checklist (`hdhr-legacy review`).
/// Holds the cursor, scroll position and enabled flags; has no terminal I/O.
public struct LineupChecklist: Sendable, Equatable {
    public enum Key: Sendable, Equatable {
        case up, down, pageUp, pageDown, home, end
        case toggle, enableAll, disableAll
        case save, quit
    }

    public enum Outcome: Sendable, Equatable {
        case `continue`
        case save
        case quit
    }

    public private(set) var channels: [Channel]
    public private(set) var cursor = 0
    public private(set) var scroll = 0
    /// Rows available for the channel list (terminal height minus header and footer).
    public var visibleRows: Int { didSet { visibleRows = max(1, visibleRows); clampScroll() } }

    private let original: [Bool]

    public init(channels: [Channel], visibleRows: Int = 20) {
        self.channels = channels
        self.visibleRows = max(1, visibleRows)
        self.original = channels.map(\.enabled)
    }

    public var enabledCount: Int { channels.filter(\.enabled).count }
    public var hasChanges: Bool { channels.map(\.enabled) != original }

    /// Indices of the rows currently on screen.
    public var visibleRange: Range<Int> {
        scroll..<min(channels.count, scroll + visibleRows)
    }

    @discardableResult
    public mutating func handle(_ key: Key) -> Outcome {
        guard !channels.isEmpty else {
            return key == .quit ? .quit : (key == .save ? .save : .continue)
        }
        switch key {
        case .up: cursor = max(0, cursor - 1)
        case .down: cursor = min(channels.count - 1, cursor + 1)
        case .pageUp: cursor = max(0, cursor - visibleRows)
        case .pageDown: cursor = min(channels.count - 1, cursor + visibleRows)
        case .home: cursor = 0
        case .end: cursor = channels.count - 1
        case .toggle: setEnabled(at: cursor, !channels[cursor].enabled)
        case .enableAll: for i in channels.indices { setEnabled(at: i, true) }
        case .disableAll: for i in channels.indices { setEnabled(at: i, false) }
        case .save: return .save
        case .quit: return .quit
        }
        clampScroll()
        return .continue
    }

    /// User choices override automatic rules. Disabling records why; enabling clears that
    /// note but keeps automatic warnings (encrypted, duplicate, ...) visible.
    private mutating func setEnabled(at i: Int, _ enabled: Bool) {
        guard channels[i].enabled != enabled else { return }
        channels[i].enabled = enabled
        if enabled {
            if channels[i].note == "excluded by user" { channels[i].note = nil }
        } else if channels[i].note == nil {
            channels[i].note = "excluded by user"
        }
    }

    private mutating func clampScroll() {
        if cursor < scroll { scroll = cursor }
        if cursor >= scroll + visibleRows { scroll = cursor - visibleRows + 1 }
        scroll = max(0, min(scroll, max(0, channels.count - visibleRows)))
    }
}
