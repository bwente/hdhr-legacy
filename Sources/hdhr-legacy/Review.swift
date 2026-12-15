// SPDX-License-Identifier: LGPL-2.1-or-later
import Foundation
import HDHRScan

/// `hdhr-legacy review`: interactive checklist for choosing which channels to register.
enum Review {
    static let headerRows = 3
    static let footerRows = 2

    static func run(document: LineupDocument, path: String, outPath: String?) throws {
        guard RawTerminal.isInteractive else {
            throw CLIError.failure("review needs an interactive terminal. Use --exclude or edit \"enabled\" in \(path) instead.")
        }
        guard !document.channels.isEmpty else {
            throw CLIError.failure("\(path) has no channels to review.")
        }

        let terminal = RawTerminal()
        var state = LineupChecklist(channels: document.channels)
        var confirmingQuit = false
        var outcome: LineupChecklist.Outcome = .continue

        try terminal.enter()
        defer { terminal.leave() }

        loop: while true {
            let size = terminal.size
            state.visibleRows = size.rows - headerRows - footerRows
            terminal.write(render(state, document: document, size: size, confirmingQuit: confirmingQuit))

            let input = terminal.readInput()
            if confirmingQuit {
                switch input {
                case .char("y"), .char("Y"): outcome = .quit; break loop
                case .char("s"), .char("S"): outcome = .save; break loop
                default: confirmingQuit = false
                }
                continue
            }
            guard let key = key(for: input) else {
                if input == .endOfInput { outcome = .quit; break loop }
                continue
            }
            switch state.handle(key) {
            case .continue: break
            case .save: outcome = .save; break loop
            case .quit:
                if state.hasChanges { confirmingQuit = true } else { outcome = .quit; break loop }
            }
        }

        terminal.leave()
        switch outcome {
        case .save:
            var updated = document
            updated.channels = state.channels
            let url = try Out.write(try updated.encoded(), to: outPath ?? path)
            print("Saved \(state.enabledCount) of \(state.channels.count) channels enabled to \(url.path)")
            let excluded = state.channels.filter { !$0.enabled }.map { $0.virtualChannel.isEmpty ? "-" : $0.virtualChannel }
            if !excluded.isEmpty { print("Excluded: \(excluded.joined(separator: ", "))") }
            print("Next: hdhr-legacy register <device> --lineup \(outPath ?? path) --dry-run")
        case .quit, .continue:
            print("No changes saved.")
        }
    }

    static func key(for input: RawTerminal.Input) -> LineupChecklist.Key? {
        switch input {
        case .up, .char("k"): .up
        case .down, .char("j"): .down
        case .pageUp: .pageUp
        case .pageDown: .pageDown
        case .home, .char("g"): .home
        case .end, .char("G"): .end
        case .char(" "), .char("x"): .toggle
        case .char("a"): .enableAll
        case .char("n"): .disableAll
        case .char("s"), .enter: .save
        case .char("q"), .escape, .interrupt: .quit
        default: nil
        }
    }

    static func render(_ state: LineupChecklist, document: LineupDocument, size: (rows: Int, columns: Int), confirmingQuit: Bool) -> String {
        let esc = "\u{1B}["
        let width = size.columns
        func fit(_ s: String) -> String { s.count > width ? String(s.prefix(width)) : s + String(repeating: " ", count: width - s.count) }

        var out = "\(esc)H"
        let title = "hdhr-legacy review — device \(document.deviceID ?? "?")  \(document.model ?? "")"
        out += "\(esc)1m" + fit(title) + "\(esc)0m\r\n"
        out += fit("") + "\r\n"
        let header = "     " + [Out.pad("Virtual", 8), Out.pad("Name", 12), Out.pad("RF", 3, right: true),
                                Out.pad("MHz", 6, right: true), Out.pad("SNQ", 4, right: true),
                                Out.pad("SEQ", 4, right: true), " Note"].joined(separator: " ")
        out += "\(esc)4m" + fit(header) + "\(esc)0m\r\n"

        let range = state.visibleRange
        for row in 0..<state.visibleRows {
            let i = range.lowerBound + row
            guard i < range.upperBound else { out += fit("") + "\r\n"; continue }
            let c = state.channels[i]
            let line = " [\(c.enabled ? "x" : " ")] " + [
                Out.pad(c.virtualChannel.isEmpty ? "-" : c.virtualChannel, 8),
                Out.pad(c.stationName.isEmpty ? "-" : c.stationName, 12),
                Out.pad(c.physicalChannel.map(String.init) ?? "?", 3, right: true),
                Out.pad(Out.mhz(c.frequency), 6, right: true),
                Out.pad(c.signalQuality.map(String.init) ?? "-", 4, right: true),
                Out.pad(c.symbolQuality.map(String.init) ?? "-", 4, right: true),
                " " + (c.note ?? ""),
            ].joined(separator: " ")
            var style = ""
            if i == state.cursor { style += "\(esc)7m" }
            if !c.enabled { style += "\(esc)2m" }
            out += style + fit(line) + "\(esc)0m\r\n"
        }

        let position = "\(state.cursor + 1)/\(state.channels.count)"
        let status = "\(state.enabledCount) of \(state.channels.count) enabled\(state.hasChanges ? " (unsaved)" : "")   \(position)"
        out += "\(esc)1m" + fit(status) + "\(esc)0m\r\n"
        let help = confirmingQuit
            ? "Discard your changes?  y = discard and quit   s = save and quit   any other key = keep editing"
            : "↑↓/jk move  space toggle  a all  n none  PgUp/PgDn  s/Enter save  q quit"
        out += fit(help)
        return out
    }
}
