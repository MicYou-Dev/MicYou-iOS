// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// A desktop typed in by hand, host plus TCP port
public struct ServerAddress: Equatable, Sendable {
    public var host: String
    public var port: UInt16

    public init(host: String, port: UInt16) {
        self.host = host
        self.port = port
    }

    /// Parses "192.168.1.5", "192.168.1.5:8554", "fe80::1" or "[fe80::1]:8554"
    /// A port in the text wins over `defaultPort`, nil when the host is empty or a port is out of range
    public init?(parsing text: String, defaultPort: Int = Int(MicYouWire.defaultPort)) {
        guard let parts = Self.parseComponents(text) else { return nil }
        let rawPort = parts.explicitPort ?? defaultPort
        guard !parts.host.isEmpty, let port = UInt16(exactly: rawPort), port > 0 else { return nil }
        self.init(host: parts.host, port: port)
    }

    /// Returns the port typed directly inside `text` (such as "192.168.1.5:9000" or "[fe80::1]:9000"),
    /// or nil when no explicit valid port is present
    public static func explicitPort(in text: String) -> UInt16? {
        guard let parts = parseComponents(text), !parts.host.isEmpty, let rawPort = parts.explicitPort,
              let port = UInt16(exactly: rawPort), port > 0 else { return nil }
        return port
    }

    private static func parseComponents(_ text: String) -> (host: String, explicitPort: Int?)? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("["), let close = text.firstIndex(of: "]") {
            let host = String(text[text.index(after: text.startIndex)..<close])
            let rest = text[text.index(after: close)...]
            if rest.hasPrefix(":") {
                guard let typed = Int(rest.dropFirst()) else { return nil }
                return (host, typed)
            }
            return rest.isEmpty ? (host, nil) : nil
        }
        if text.count(where: { $0 == ":" }) == 1, let colon = text.firstIndex(of: ":") {
            // More than one colon is a bare IPv6 address
            guard let typed = Int(text[text.index(after: colon)...]) else { return nil }
            return (String(text[..<colon]), typed)
        }
        return (text, nil)
    }
}
