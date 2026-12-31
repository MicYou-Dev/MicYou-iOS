// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

enum ProjectLinks {
    static let repository = URL(string: "https://github.com/MicYou-Dev/MicYou-iOS")!
    static let releases = URL(string: "https://github.com/MicYou-Dev/MicYou-iOS/releases/latest")!
    static let desktop = URL(string: "https://github.com/MicYou-Dev/MicYou")!
    static let discussions = URL(string: "https://github.com/MicYou-Dev/MicYou/discussions")!
    static var website: URL { site("") }
    static var quickStart: URL { site("docs/quick-start") }
    static var faq: URL { site("docs/faq") }
    static var privacyPolicy: URL { site("docs/privacy") }
    static let qqGroup = URL(string: "https://qm.qq.com/q/V16hPpWPKO")!
    static let qqGroupNumber = "995452107"
    static let telegram = URL(string: "https://t.me/MicYouChannel")!

    /// A page on the website in the app's language, which serves English under /en and Traditional Chinese under /zh-TW
    /// The www host directly, the bare domain only redirects there
    private static func site(_ path: String) -> URL {
        let prefix = switch Bundle.main.preferredLocalizations.first {
        case "zh-Hans": ""
        case "zh-Hant": "zh-TW/"
        default: "en/"
        }
        return URL(string: "https://www.micyou.top/\(prefix)\(path)")!
    }

    /// A new issue from one of the forms in .github/ISSUE_TEMPLATE, fields keyed by their id
    static func newIssue(template: String, fields: [String: String]) -> URL {
        // URLComponents leaves + and & alone in query values, GitHub would read them as a space and a new field
        let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=?#"))
        let query = (["template": template].merging(fields) { $1 })
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&")
        return URL(string: "\(repository.absoluteString)/issues/new?\(query)")!
    }
}
