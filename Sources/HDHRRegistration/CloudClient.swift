// SPDX-License-Identifier: LGPL-2.1-or-later
import Foundation

/// Replaces secrets with a placeholder before anything is printed, logged or exported.
public enum Redact {
    public static let placeholder = "REDACTED"

    public static func deviceAuth(_ text: String, token: String?) -> String {
        var result = text
        if let token, !token.isEmpty {
            result = result.replacingOccurrences(of: token, with: placeholder)
        }
        // Belt and braces: any DeviceAuth query parameter.
        if let regex = try? NSRegularExpression(pattern: "(DeviceAuth=)[^&\\s\"]+") {
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: "$1\(placeholder)")
        }
        if let regex = try? NSRegularExpression(pattern: "(\"DeviceAuth\"\\s*:\\s*\")[^\"]*") {
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: "$1\(placeholder)")
        }
        return result
    }
}

public struct CloudResponse: Sendable {
    public var statusCode: Int
    public var headers: [String: String]
    public var body: Data

    public var bodyText: String { String(decoding: body, as: UTF8.self) }
    public var isSuccess: Bool { (200..<300).contains(statusCode) }
}

public enum CloudError: Error, CustomStringConvertible {
    case invalidURL(String)
    case transport(String)

    public var description: String {
        switch self {
        case .invalidURL(let s): "Invalid URL: \(s)"
        case .transport(let s): "Network error talking to SiliconDust: \(s)"
        }
    }
}

/// Client for the SiliconDust cloud endpoints used by legacy tuners.
public struct CloudClient: Sendable {
    public static let defaultAPIBase = URL(string: "https://api.hdhomerun.com")!
    public static func userAgent(version: String) -> String {
        "hdhr-legacy-setup/\(version) (macOS; open source)"
    }

    public var apiBase: URL
    public var timeout: TimeInterval
    public var userAgent: String

    public init(apiBase: URL = CloudClient.defaultAPIBase, timeout: TimeInterval = 30, version: String = "dev") {
        self.apiBase = apiBase
        self.timeout = timeout
        self.userAgent = Self.userAgent(version: version)
    }

    /// `POST /device/sync?LegacyChannelScan=1&DeviceAuth=<token>` (docs/protocol.md §3.2).
    public func syncURL(deviceAuth: String) throws -> URL {
        var components = URLComponents(url: apiBase.appendingPathComponent("device/sync"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "LegacyChannelScan", value: "1"),
            URLQueryItem(name: "DeviceAuth", value: deviceAuth),
        ]
        guard let url = components?.url else { throw CloudError.invalidURL(apiBase.absoluteString) }
        return url
    }

    /// Build the registration request.
    ///
    /// The Windows tool uses `WebClient.UploadData`, which sets no Content-Type of its own.
    /// URLSession would otherwise add `application/x-www-form-urlencoded` to a POST body, so
    /// the type is set explicitly; `contentType` lets that inference be tested.
    public func syncRequest(deviceAuth: String, payload: String, contentType: String? = "application/json") throws -> URLRequest {
        var request = URLRequest(url: try syncURL(deviceAuth: deviceAuth), timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.httpBody = Data(payload.utf8)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let contentType { request.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        request.cachePolicy = .reloadIgnoringLocalCacheData
        return request
    }

    /// Transmit a registration. Callers MUST obtain explicit user approval first.
    public func send(_ request: URLRequest) async throws -> CloudResponse {
        try await perform(request)
    }

    /// Read-only: fetch the lineup the official app would see.
    public func fetchLineup(lineupURL: String) async throws -> CloudResponse {
        guard let url = URL(string: lineupURL) else { throw CloudError.invalidURL(Redact.deviceAuth(lineupURL, token: nil)) }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        return try await perform(request)
    }

    private func perform(_ request: URLRequest) async throws -> CloudResponse {
        let config = URLSessionConfiguration.ephemeral // no cookies, no cache on disk
        config.httpCookieStorage = nil
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (data, response) = try await session.data(for: request)
            let http = response as? HTTPURLResponse
            var headers: [String: String] = [:]
            for (k, v) in http?.allHeaderFields ?? [:] { headers["\(k)"] = "\(v)" }
            return CloudResponse(statusCode: http?.statusCode ?? -1, headers: headers, body: data)
        } catch {
            throw CloudError.transport(error.localizedDescription)
        }
    }
}

/// Summary of a cloud lineup body, whose populated schema is not yet known.
public struct CloudLineupSummary: Sendable {
    public var isNull: Bool
    public var entryCount: Int?
    public var sampleEntries: [String]

    public init(body: Data) {
        let object = try? JSONSerialization.jsonObject(with: body, options: [.fragmentsAllowed])
        isNull = object == nil || object is NSNull
        if let array = object as? [Any] {
            entryCount = array.count
            sampleEntries = array.prefix(5).compactMap { item in
                guard let data = try? JSONSerialization.data(withJSONObject: item, options: [.sortedKeys]) else { return nil }
                return String(decoding: data, as: UTF8.self)
            }
        } else {
            entryCount = nil
            sampleEntries = []
        }
    }
}
