// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// How this build was installed, used to tailor update guidance without hardcoding bundle identifiers
public enum AppDistribution: Equatable, Sendable {
    case sideload
    case testFlight
    case appStore

    /// Sideloaded, development and ad-hoc builds embed a provisioning profile;
    /// TestFlight and App Store builds do not, and differ by receipt filename
    public static func detect(
        hasProvisioningProfile: Bool,
        receiptLastPathComponent: String?,
        isDebug: Bool = false
    ) -> AppDistribution {
        if isDebug || hasProvisioningProfile { return .sideload }
        switch receiptLastPathComponent {
        case "sandboxReceipt": return .testFlight
        case "receipt": return .appStore
        default: return .sideload
        }
    }

    public var isTestFlight: Bool { self == .testFlight }

    /// Sideloaded installs link to GitHub Releases for IPA downloads
    public var usesExternalDownload: Bool { self == .sideload }

    /// App Store and TestFlight deliver updates through Apple, and App Review runs with a sandbox receipt
    /// indistinguishable from TestFlight, so in-app GitHub update checks only run for sideloaded installs
    public var checksForUpdates: Bool { self == .sideload }
}
