//
//  PrivacyPolicyView.swift
//  Airwaytracker
//
//  Shows the privacy policy inside the app (works offline), with a link to
//  the web copy that the App Store listing points to.
//

import SwiftUI

enum AppLinks {
    /// Hosted with Firebase Hosting from hosting/public/privacy.html.
    /// Put this same address in App Store Connect > App Privacy.
    static let privacyPolicy = URL(string: "https://airwaytracker.web.app/privacy")!
}

struct PrivacyPolicyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                    blockView(block)
                }

                Link(destination: AppLinks.privacyPolicy) {
                    Label("Open on the web", systemImage: "safari")
                }
                .padding(.top, 16)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(AppBackground())
        .navigationTitle("Privacy Policy")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Markdown, line by line

    private enum Block {
        case title(String)
        case heading(String)
        case bullet(String)
        case paragraph(String)
    }

    private var blocks: [Block] {
        PrivacyPolicyText.markdown
            .components(separatedBy: "\n")
            .compactMap { line -> Block? in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty { return nil }
                if trimmed.hasPrefix("## ") { return .heading(String(trimmed.dropFirst(3))) }
                if trimmed.hasPrefix("# ") { return .title(String(trimmed.dropFirst(2))) }
                if trimmed.hasPrefix("- ") { return .bullet(String(trimmed.dropFirst(2))) }
                return .paragraph(trimmed)
            }
    }

    @ViewBuilder
    private func blockView(_ block: Block) -> some View {
        switch block {
        case .title(let text):
            Text(text).font(.title2.bold())
        case .heading(let text):
            Text(text).font(.headline).padding(.top, 12)
        case .bullet(let text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("•")
                Text(rich(text))
            }
            .font(.callout)
        case .paragraph(let text):
            Text(rich(text)).font(.callout)
        }
    }

    private func rich(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text)) ?? AttributedString(text)
    }
}
