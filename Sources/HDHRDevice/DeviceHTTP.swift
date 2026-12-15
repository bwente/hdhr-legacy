// SPDX-License-Identifier: LGPL-2.1-or-later
import Foundation

/// Local HTTP interface of the device (LAN only).
public enum DeviceHTTP {
    public static func discoverJSON(ip: String, timeout: TimeInterval = 5) async throws -> DiscoverJSON {
        guard let url = URL(string: "http://\(ip)/discover.json") else {
            throw DeviceError.http("invalid address \(ip)")
        }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw DeviceError.http("discover.json returned \((response as? HTTPURLResponse)?.statusCode ?? -1)")
        }
        return try JSONDecoder().decode(DiscoverJSON.self, from: data)
    }
}
