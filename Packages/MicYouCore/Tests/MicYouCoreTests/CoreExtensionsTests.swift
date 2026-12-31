// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MicYouProtocol
import Testing
@testable import MicYouCore

@Suite struct LinkHealthTests {
    @Test func latencyTiers() {
        #expect(LinkHealth.forLatency(ms: 0) == .good)
        #expect(LinkHealth.forLatency(ms: 79) == .good)
        #expect(LinkHealth.forLatency(ms: 80) == .fair)
        #expect(LinkHealth.forLatency(ms: 179) == .fair)
        #expect(LinkHealth.forLatency(ms: 180) == .poor)
    }

    @Test func packetLossTiers() {
        #expect(LinkHealth.forPacketLoss(0) == .good)
        #expect(LinkHealth.forPacketLoss(0.009) == .good)
        #expect(LinkHealth.forPacketLoss(0.01) == .fair)
        #expect(LinkHealth.forPacketLoss(0.049) == .fair)
        #expect(LinkHealth.forPacketLoss(0.05) == .poor)
        #expect(LinkHealth.forPacketLoss(.nan) == .poor)
    }
}

@Suite struct DistributionTests {
    @Test func detectsChannels() {
        #expect(AppDistribution.detect(hasProvisioningProfile: true, receiptLastPathComponent: "sandboxReceipt") == .sideload)
        #expect(AppDistribution.detect(hasProvisioningProfile: false, receiptLastPathComponent: "sandboxReceipt", isDebug: true) == .sideload)
        #expect(AppDistribution.detect(hasProvisioningProfile: false, receiptLastPathComponent: "sandboxReceipt") == .testFlight)
        #expect(AppDistribution.detect(hasProvisioningProfile: false, receiptLastPathComponent: "receipt") == .appStore)
        #expect(AppDistribution.detect(hasProvisioningProfile: false, receiptLastPathComponent: nil) == .sideload)
    }

    @Test func externalDownloadAndUpdateChecksOnlyForSideload() {
        #expect(AppDistribution.sideload.usesExternalDownload)
        #expect(!AppDistribution.testFlight.usesExternalDownload)
        #expect(!AppDistribution.appStore.usesExternalDownload)
        #expect(AppDistribution.sideload.checksForUpdates)
        #expect(!AppDistribution.testFlight.checksForUpdates)
        #expect(!AppDistribution.appStore.checksForUpdates)
    }
}

@Suite struct RecentHostsTests {
    @Test func omitsDefaultPortAndKeepsCustomPort() {
        #expect(RecentHosts.entry(for: ServerAddress(host: "192.168.1.5", port: MicYouWire.defaultPort)) == "192.168.1.5")
        #expect(RecentHosts.entry(for: ServerAddress(host: "192.168.1.5", port: 9000)) == "192.168.1.5:9000")
        #expect(RecentHosts.entry(for: ServerAddress(host: "fe80::1", port: MicYouWire.defaultPort)) == "fe80::1")
        #expect(RecentHosts.entry(for: ServerAddress(host: "fe80::1", port: 9000)) == "[fe80::1]:9000")
    }

    @Test func splitsSavedEntriesBackIntoHostAndPort() {
        let plain = RecentHosts.split("192.168.1.5")
        #expect(plain?.host == "192.168.1.5")
        #expect(plain?.port == Int(MicYouWire.defaultPort))

        let custom = RecentHosts.split("192.168.1.5:9000")
        #expect(custom?.host == "192.168.1.5")
        #expect(custom?.port == 9000)

        let ipv6 = RecentHosts.split("[fe80::1]:9000")
        #expect(ipv6?.host == "fe80::1")
        #expect(ipv6?.port == 9000)
    }

    @Test func matchesAcrossInputStyles() {
        #expect(RecentHosts.matches("192.168.1.5:9000", host: "192.168.1.5", port: 9000))
        #expect(RecentHosts.matches("192.168.1.5:9000", host: "192.168.1.5:9000", port: Int(MicYouWire.defaultPort)))
        #expect(!RecentHosts.matches("192.168.1.5:9000", host: "192.168.1.5", port: Int(MicYouWire.defaultPort)))
    }
}

@Suite struct DurationFormatTests {
    @Test func formatsMinutesAndHours() {
        let start = Date(timeIntervalSinceReferenceDate: 1000)
        #expect(DurationFormat.elapsed(from: start, to: start.addingTimeInterval(-5)) == "0:00")
        #expect(DurationFormat.elapsed(from: start, to: start.addingTimeInterval(6)) == "0:06")
        #expect(DurationFormat.elapsed(from: start, to: start.addingTimeInterval(754)) == "12:34")
        #expect(DurationFormat.elapsed(from: start, to: start.addingTimeInterval(3723)) == "1:02:03")
    }
}

@Suite struct LicenseTextParserTests {
    @Test func parsesHeadingsSectionsIndentsAndLists() {
        let sample = """
                  GNU GENERAL PUBLIC LICENSE
                       Version 3

        0. Definitions.

        This is a sentence.  It continues on the next line
        which is long enough to be reflowed into one paragraph.

            Indented example line that exceeds forty eight characters
            and continues here.

        - First line of a list item
          followed by a long explanation that exceeds forty eight characters in total.
        """
        let paragraphs = LicenseParagraph.parse(sample)
        #expect(paragraphs.count == 5)
        #expect(paragraphs[0].style == .heading)
        #expect(paragraphs[0].text == "GNU GENERAL PUBLIC LICENSE\nVersion 3")
        #expect(paragraphs[1].style == .section)
        #expect(paragraphs[1].text == "0. Definitions.")
        #expect(paragraphs[2].style == .body)
        #expect(!paragraphs[2].text.contains(".  "))
        #expect(paragraphs[3].style == .indented)
        #expect(paragraphs[4].style == .body)
        #expect(paragraphs[4].text.hasPrefix("- First line of a list item\n"))
    }
}
