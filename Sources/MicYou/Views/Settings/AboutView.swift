// SPDX-License-Identifier: GPL-3.0-or-later

import MicYouCore
import MicYouProtocol
import MicYouShared
import SwiftUI
import os

struct AboutView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var copies = 0
    @State private var copied = false
    @State private var isExportingLogs = false
    @State private var logExportFailed = false
    @State private var shownRelease: AppRelease?

    var body: some View {
        Form {
            Section {
                AboutHeader()
            }
            .listRowBackground(Color.clear)

            if Diagnostics.distribution.checksForUpdates {
                updatesSection
            }

            Section {
                LabeledContent(L10n.About.protocolLabel, value: L10n.About.protocolValue)
                LabeledContent(L10n.About.defaultPort, value: String(MicYouWire.defaultPort))
            }

            Section(L10n.About.help) {
                LinkRow(
                    title: L10n.About.quickStart, detail: "micyou.top",
                    systemImage: "book.fill", color: .teal,
                    url: ProjectLinks.quickStart
                )
                LinkRow(
                    title: L10n.About.faq, detail: "micyou.top",
                    systemImage: "questionmark", color: .orange,
                    url: ProjectLinks.faq
                )
                Button {
                    settings.replayIntroduction()
                } label: {
                    RowLabel(title: L10n.About.replayIntroduction, systemImage: "hand.wave.fill", color: .mint)
                }
            }

            Section {
                LinkRow(
                    title: L10n.About.reportBug, detail: "GitHub Issues",
                    systemImage: "ladybug.fill", color: .red,
                    url: IssueReport.bug(model: model)
                )
                LinkRow(
                    title: L10n.About.requestFeature, detail: "GitHub Issues",
                    systemImage: "lightbulb.fill", color: .yellow,
                    url: IssueReport.feature()
                )
                Button {
                    UIPasteboard.general.string = diagnostics
                    copies += 1
                    withAnimation(reduceMotion ? nil : Motion.state) { copied = true }
                } label: {
                    RowLabel(
                        title: copied ? L10n.About.copied : L10n.About.copyDiagnostics,
                        detail: L10n.About.copyDiagnosticsDetail,
                        systemImage: copied ? "checkmark" : "doc.on.clipboard.fill",
                        color: copied ? .green : .gray
                    )
                }
                .sensoryFeedback(.success, trigger: copies)
                .task(id: copies) {
                    guard copies > 0 else { return }
                    try? await Task.sleep(for: .seconds(2))
                    withAnimation(reduceMotion ? nil : Motion.state) { copied = false }
                }
                Button(action: exportLogs) {
                    HStack {
                        RowLabel(
                            title: isExportingLogs ? L10n.About.preparingLogs : L10n.About.exportLogs,
                            detail: L10n.About.exportLogsDetail,
                            systemImage: "doc.text.fill", color: .brown
                        )
                        Spacer(minLength: 8)
                        if isExportingLogs {
                            ProgressView()
                        }
                    }
                }
                .disabled(isExportingLogs)
            } header: {
                Text(L10n.About.feedback)
            } footer: {
                Text(L10n.About.feedbackFooter)
            }

            Section(L10n.About.community) {
                LinkRow(
                    title: L10n.About.qqGroup, detail: ProjectLinks.qqGroupNumber,
                    systemImage: "person.2.fill", color: Color(red: 0.07, green: 0.72, blue: 0.96),
                    url: ProjectLinks.qqGroup
                )
                .contextMenu {
                    Button(L10n.About.copy, systemImage: "doc.on.doc") {
                        UIPasteboard.general.string = ProjectLinks.qqGroupNumber
                    }
                }
                LinkRow(
                    title: L10n.About.telegram, detail: "@MicYouChannel",
                    systemImage: "paperplane.fill", color: Color(red: 0.17, green: 0.65, blue: 0.88),
                    url: ProjectLinks.telegram
                )
                LinkRow(
                    title: L10n.About.discussions, detail: "github.com/MicYou-Dev/MicYou",
                    systemImage: "bubble.left.and.bubble.right.fill", color: .purple,
                    url: ProjectLinks.discussions
                )
                LinkRow(
                    title: L10n.About.website, detail: "micyou.top",
                    systemImage: "globe", color: .blue,
                    url: ProjectLinks.website
                )
            }

            Section(L10n.About.project) {
                LinkRow(
                    title: L10n.About.desktop, detail: "github.com/MicYou-Dev/MicYou",
                    systemImage: "desktopcomputer", color: .indigo,
                    url: ProjectLinks.desktop
                )
                LinkRow(
                    title: L10n.About.sourceCode, detail: "github.com/MicYou-Dev/MicYou-iOS",
                    systemImage: "chevron.left.forwardslash.chevron.right", color: Color(white: 0.25),
                    url: ProjectLinks.repository
                )
            }

            Section {
                LinkRow(
                    title: L10n.About.privacyPolicy, detail: "micyou.top",
                    systemImage: "hand.raised.fill", color: .blue,
                    url: ProjectLinks.privacyPolicy
                )
                NavigationLink {
                    AcknowledgementsView()
                } label: {
                    RowLabel(
                        title: L10n.About.acknowledgements, detail: "GPL-3.0-or-later",
                        systemImage: "heart.fill", color: .pink
                    )
                }
            } footer: {
                Text(verbatim: "© 2026 ChouChiu")
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
            }
        }
        .navigationTitle(L10n.About.title)
        .navigationBarTitleDisplayMode(.inline)
        .releaseNotesSheet($shownRelease)
        .alert(L10n.About.exportLogsFailedTitle, isPresented: $logExportFailed) {
            Button(L10n.Common.done, role: .cancel) {}
        } message: {
            Text(L10n.About.exportLogsFailedMessage)
        }
    }

    private var diagnostics: String { Diagnostics.report(model: model) }

    private var updatesSection: some View {
        @Bindable var settings = settings
        let updates = model.updates
        return Section {
            Button {
                if case .available(let release) = updates.state {
                    release.show(notes: $shownRelease, openURL: openURL)
                } else {
                    updates.check()
                }
            } label: {
                HStack {
                    RowLabel(title: updateTitle, detail: updateDetail, systemImage: "arrow.down.circle.fill", color: .green)
                    Spacer(minLength: 8)
                    if updates.state == .checking {
                        ProgressView()
                    } else if case .available(let release) = updates.state, release.notes == nil {
                        Image(systemName: "arrow.up.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(.rect)
            }
            .disabled(updates.state == .checking)
            .adaptiveAnimation(value: updates.state)
            Toggle(isOn: $settings.autoCheckUpdates) {
                Text(L10n.About.autoCheckUpdates)
                Text(L10n.About.autoCheckUpdatesDetail)
            }
        } header: {
            Text(L10n.About.updates)
        } footer: {
            Text(L10n.About.updatesFooter)
        }
    }

    private var updateTitle: String {
        if case .available(let release) = model.updates.state {
            return L10n.About.downloadVersion(release.version.description)
        }
        return L10n.About.releases
    }

    private var updateDetail: String {
        switch model.updates.state {
        case .idle, .available: L10n.About.currentVersion(Diagnostics.version)
        case .checking: L10n.About.checkingUpdates
        case .upToDate: L10n.About.upToDate
        case .failed: L10n.About.updateCheckFailed
        }
    }

    /// Reads the logs in the background and shares the file once it is written, the page stays responsive meanwhile
    private func exportLogs() {
        isExportingLogs = true
        let header = diagnostics
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try LogExport.write(header: header) }
            }.value
            isExportingLogs = false
            switch result {
            case .success(let url):
                ShareSheet.present([url])
            case .failure(let error):
                Logger.micyou("model").error("Exporting logs failed: \(String(describing: error), privacy: .public)")
                logExportFailed = true
            }
        }
    }
}
