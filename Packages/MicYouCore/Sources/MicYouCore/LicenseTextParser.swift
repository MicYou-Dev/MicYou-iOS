// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// One paragraph of a plain text license, which wraps its lines at about 76 columns
public struct LicenseParagraph: Identifiable, Equatable, Sendable {
    public enum Style: Equatable, Sendable {
        /// Centered title lines such as the GPL heading, kept as they are
        case heading
        /// Numbered section titles
        case section
        /// Indented examples, joined but kept indented
        case indented
        case body
    }

    public let id: Int
    public let text: String
    public let style: Style

    public init(id: Int, text: String, style: Style) {
        self.id = id
        self.text = text
        self.style = style
    }

    public static func parse(_ text: String) -> [LicenseParagraph] {
        var blocks: [[Substring]] = [[]]
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.allSatisfy(\.isWhitespace) {
                if !(blocks.last?.isEmpty ?? true) { blocks.append([]) }
            } else {
                blocks[blocks.count - 1].append(line)
            }
        }
        return blocks.filter { !$0.isEmpty }.enumerated().map { index, lines in
            let indents = lines.map { $0.prefix { $0 == " " }.count }
            // The GPL puts two spaces after a sentence, which looks like a gap once reflowed
            let trimmed = lines.map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ".  ", with: ". ") }
            if indents.allSatisfy({ $0 >= 10 }) {
                return LicenseParagraph(id: index, text: trimmed.joined(separator: "\n"), style: .heading)
            }
            // Numbered section titles of the GPL such as "0. Definitions."
            if trimmed.count == 1, trimmed[0].count < 48, trimmed[0].first?.isNumber == true {
                return LicenseParagraph(id: index, text: trimmed[0], style: .section)
            }
            // Short lines such as a name above its copyright line were broken on purpose
            if trimmed.allSatisfy({ $0.count < 48 }) {
                return LicenseParagraph(id: index, text: trimmed.joined(separator: "\n"), style: .body)
            }
            if indents.allSatisfy({ $0 >= 4 }) {
                return LicenseParagraph(id: index, text: trimmed.joined(separator: " "), style: .indented)
            }
            // A list item keeps its first line, the indented lines under it read as one sentence
            if trimmed[0].hasPrefix("- ") && trimmed.count > 1 {
                let rest = trimmed.dropFirst().joined(separator: " ")
                return LicenseParagraph(id: index, text: "\(trimmed[0])\n\(rest)", style: .body)
            }
            return LicenseParagraph(id: index, text: trimmed.joined(separator: " "), style: .body)
        }
    }
}
