//
//  BagTagReaderCard.swift
//  Airwaytracker
//
//  Type the number off a real bag tag to see which airline issued it and
//  whether it's a rush bag. Nothing typed here is saved or sent anywhere.
//

import SwiftUI

struct BagTagReaderCard: View {
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Read a Tag Number", systemImage: "barcode")

            TextField("10 digits, or AA 855606", text: $text)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .font(.title3.monospacedDigit())
                .padding(10)
                .background(AppTheme.subtleFill, in: RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous))

            if let tag = BagTagNumber(text) {
                result(tag)
            } else {
                Text("Type the number printed under the barcode.")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.secondaryText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    @ViewBuilder
    private func result(_ tag: BagTagNumber) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let issuer = tag.issuer {
                Text(verbatim: "\(issuer.name) (\(issuer.code))")
                    .font(.headline)
                    .foregroundStyle(AppTheme.primaryText)
            } else {
                Text("Airline not in the app's list")
                    .font(.headline)
                    .foregroundStyle(AppTheme.primaryText)
            }

            if let kind = tag.kind {
                StatusPill(text: kind.title, color: color(for: kind))
                Text(localizing: kind.explanation)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 16) {
                if let number = tag.issuerNumber {
                    detail("Airline number", number)
                }
                detail("Bag number", tag.serial)
                if tag.issuerNumber != nil, let short = tag.shortForm {
                    detail("Short form", short)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func detail(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(AppTheme.secondaryText)
            Text(verbatim: value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(AppTheme.primaryText)
        }
    }

    private func color(for kind: BagTagNumber.Kind) -> Color {
        switch kind {
        case .rush: return AppTheme.danger
        case .fallback: return AppTheme.warning
        case .normal, .interline: return AppTheme.accent
        }
    }
}
