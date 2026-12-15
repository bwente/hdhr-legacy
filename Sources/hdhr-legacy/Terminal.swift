// SPDX-License-Identifier: LGPL-2.1-or-later
import Darwin
import Foundation

/// Minimal raw-mode terminal for the interactive checklist. No dependencies.
final class RawTerminal {
    private var original = termios()
    private var active = false

    static var isInteractive: Bool { isatty(STDIN_FILENO) == 1 && isatty(STDOUT_FILENO) == 1 }

    func enter() throws {
        guard tcgetattr(STDIN_FILENO, &original) == 0 else {
            throw CLIError.failure("Unable to read terminal settings.")
        }
        var raw = original
        // No line buffering, no echo, no signals (Ctrl-C arrives as a key), no CR translation.
        raw.c_lflag &= ~tcflag_t(ICANON | ECHO | ISIG | IEXTEN)
        raw.c_iflag &= ~tcflag_t(IXON | ICRNL)
        withUnsafeMutablePointer(to: &raw.c_cc) {
            $0.withMemoryRebound(to: cc_t.self, capacity: Int(NCCS)) { cc in
                cc[Int(VMIN)] = 1
                cc[Int(VTIME)] = 0
            }
        }
        guard tcsetattr(STDIN_FILENO, TCSAFLUSH, &raw) == 0 else {
            throw CLIError.failure("Unable to switch the terminal to interactive mode.")
        }
        active = true
        write("\u{1B}[?1049h\u{1B}[?25l") // alternate screen, hide cursor
    }

    func leave() {
        guard active else { return }
        write("\u{1B}[?25h\u{1B}[?1049l") // show cursor, main screen
        tcsetattr(STDIN_FILENO, TCSAFLUSH, &original)
        active = false
    }

    deinit { leave() }

    func write(_ s: String) {
        FileHandle.standardOutput.write(Data(s.utf8))
    }

    var size: (rows: Int, columns: Int) {
        var w = winsize()
        if ioctl(STDOUT_FILENO, TIOCGWINSZ, &w) == 0, w.ws_row > 0, w.ws_col > 0 {
            return (Int(w.ws_row), Int(w.ws_col))
        }
        return (24, 80)
    }

    private func readByte(timeoutMs: Int32? = nil) -> UInt8? {
        if let timeoutMs {
            var fds = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
            guard poll(&fds, 1, timeoutMs) > 0 else { return nil }
        }
        var byte: UInt8 = 0
        return Darwin.read(STDIN_FILENO, &byte, 1) == 1 ? byte : nil
    }

    enum Input: Equatable {
        case up, down, pageUp, pageDown, home, end
        case char(Character)
        case enter, escape, interrupt
        case unknown
        case endOfInput
    }

    /// Blocks for one key press and decodes common escape sequences.
    func readInput() -> Input {
        guard let b = readByte() else { return .endOfInput }
        switch b {
        case 3: return .interrupt
        case 4: return .endOfInput
        case 10, 13: return .enter
        case 27:
            // A lone ESC versus the start of an escape sequence.
            guard let b2 = readByte(timeoutMs: 40) else { return .escape }
            guard b2 == UInt8(ascii: "[") || b2 == UInt8(ascii: "O") else { return .unknown }
            guard let b3 = readByte(timeoutMs: 40) else { return .escape }
            switch b3 {
            case UInt8(ascii: "A"): return .up
            case UInt8(ascii: "B"): return .down
            case UInt8(ascii: "H"): return .home
            case UInt8(ascii: "F"): return .end
            case UInt8(ascii: "1"), UInt8(ascii: "4"), UInt8(ascii: "5"), UInt8(ascii: "6"):
                let tilde = readByte(timeoutMs: 40)
                guard tilde == UInt8(ascii: "~") else { return .unknown }
                switch b3 {
                case UInt8(ascii: "1"): return .home
                case UInt8(ascii: "4"): return .end
                case UInt8(ascii: "5"): return .pageUp
                default: return .pageDown
                }
            default: return .unknown
            }
        default:
            return b < 128 ? .char(Character(UnicodeScalar(b))) : .unknown
        }
    }
}
