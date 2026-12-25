// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MicYouProtocol

/// Formats and parses entries in the recent manual addresses list, preserving custom ports
public enum RecentHosts {
    /// Omits the default port to stay readable, wraps IPv6 hosts in brackets when a custom port is kept
    public static func entry(for address: ServerAddress, defaultPort: UInt16 = MicYouWire.defaultPort) -> String {
        guard address.port != defaultPort else { return address.host }
        if address.host.contains(":") {
            return "[\(address.host)]:\(address.port)"
        }
        return "\(address.host):\(address.port)"
    }

    /// Restores host and port fields from a remembered entry
    public static func split(_ entry: String, defaultPort: UInt16 = MicYouWire.defaultPort) -> (host: String, port: Int)? {
        guard let address = ServerAddress(parsing: entry, defaultPort: Int(defaultPort)) else { return nil }
        return (address.host, Int(address.port))
    }

    /// True when `entry` points to the same host and port as the current manual inputs
    public static func matches(
        _ entry: String,
        host: String,
        port: Int,
        defaultPort: UInt16 = MicYouWire.defaultPort
    ) -> Bool {
        guard let remembered = ServerAddress(parsing: entry, defaultPort: Int(defaultPort)),
              let current = ServerAddress(parsing: host, defaultPort: port)
        else { return false }
        return remembered == current
    }
}
