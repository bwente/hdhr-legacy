// SPDX-License-Identifier: LGPL-2.1-or-later
import Foundation

/// Tiny argument parser: positionals, `--key value`, `--key=value`, and boolean flags.
struct Arguments {
    var positionals: [String] = []
    var options: [String: String] = [:]
    var flags: Set<String> = []

    /// Options that take a value; everything else starting with `-` is a flag.
    static let valued: Set<String> = [
        "tuner", "source", "out", "raw", "device-id", "lineup", "exclude", "content-type", "api-base", "ip",
    ]

    init(_ args: [String]) throws {
        var i = 0
        while i < args.count {
            let a = args[i]
            if a == "-v" { flags.insert("verbose"); i += 1; continue }
            if a.hasPrefix("--") {
                let key = String(a.dropFirst(2))
                if let eq = key.firstIndex(of: "=") {
                    options[String(key[..<eq])] = String(key[key.index(after: eq)...])
                    i += 1
                    continue
                }
                if Self.valued.contains(key) {
                    guard i + 1 < args.count else { throw CLIError.usage("--\(key) needs a value") }
                    options[key] = args[i + 1]
                    i += 2
                } else {
                    flags.insert(key)
                    i += 1
                }
                continue
            }
            if a == "-h" { flags.insert("help"); i += 1; continue }
            positionals.append(a)
            i += 1
        }
    }

    func positional(_ index: Int, _ name: String) throws -> String {
        guard index < positionals.count else { throw CLIError.usage("missing <\(name)>") }
        return positionals[index]
    }

    func int(_ key: String) throws -> Int? {
        guard let v = options[key] else { return nil }
        guard let n = Int(v) else { throw CLIError.usage("--\(key) must be a number") }
        return n
    }

    func list(_ key: String) -> [String] {
        (options[key] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

enum CLIError: Error, CustomStringConvertible {
    case usage(String)
    case failure(String)

    var description: String {
        switch self {
        case .usage(let s): "\(s)\nRun `hdhr-legacy help` for usage."
        case .failure(let s): s
        }
    }
}
