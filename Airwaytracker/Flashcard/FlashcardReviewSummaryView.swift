//
//  FlashcardReviewSummaryView.swift
//  Airwaytrack
//
//  Created by CodeU on 6/14/25.
//

import SwiftUI

struct FlashcardReviewSummaryView: View {
    @Binding var reviewedFlashcards: [FlashcardsView.Flashcard]
    @Binding var needsReviewFlashcards: [FlashcardsView.Flashcard]
    @Binding var currentCardIndex: Int  // Keep this binding

    var body: some View {
        VStack(spacing: AppTheme.Spacing.l) {
            // Score at a glance.
            HStack(spacing: AppTheme.Spacing.m) {
                scoreTile(count: reviewedFlashcards.count, label: "All Set", systemImage: "checkmark.circle.fill", color: AppTheme.positive)
                scoreTile(count: needsReviewFlashcards.count, label: "Needs Review", systemImage: "arrow.counterclockwise.circle.fill", color: AppTheme.warning)
            }
            .padding(.horizontal, AppTheme.screenPadding)
            .padding(.top, AppTheme.Spacing.s)

            if reviewedFlashcards.isEmpty && needsReviewFlashcards.isEmpty {
                EmptyStateView(
                    systemImage: "rectangle.on.rectangle.angled",
                    title: "Nothing reviewed yet",
                    message: "Swipe through some cards and your results will show up here."
                )
            } else {
                List {
                    if !reviewedFlashcards.isEmpty {
                        Section(header: ListSectionHeader(title: "All Set", systemImage: "checkmark.circle.fill", count: reviewedFlashcards.count)) {
                            ForEach(reviewedFlashcards) { card in
                                cardRow(card)
                            }
                        }
                    }

                    if !needsReviewFlashcards.isEmpty {
                        Section(header: ListSectionHeader(title: "Needs Review", systemImage: "arrow.counterclockwise.circle.fill", count: needsReviewFlashcards.count)) {
                            ForEach(needsReviewFlashcards) { card in
                                cardRow(card)
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }

            Button(role: .destructive) {
                // Reset the review summary only if desired by the user
                Haptics.warning()
                reviewedFlashcards.removeAll()
                needsReviewFlashcards.removeAll()
                // Don't reset currentCardIndex unless explicitly requested (optional)
            } label: {
                Label("Reset Summary", systemImage: "arrow.counterclockwise")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(SecondaryButtonStyle(color: AppTheme.danger))
            .padding(.horizontal, AppTheme.screenPadding)
            .padding(.bottom, AppTheme.Spacing.l)
        }
        .background(AppBackground())
        .navigationTitle("Review Summary")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func cardRow(_ card: FlashcardsView.Flashcard) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(card.question)
                .font(.headline)
                .foregroundStyle(AppTheme.primaryText)
            Text(card.answer)
                .font(.subheadline)
                .foregroundStyle(AppTheme.secondaryText)
        }
        .padding(.vertical, 4)
        .listRowBackground(AppTheme.cardFill)
    }

    private func scoreTile(count: Int, label: String, systemImage: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundStyle(color)
            Text("\(count)")
                .font(AppTheme.Typography.display)
                .foregroundStyle(AppTheme.primaryText)
                .contentTransition(.numericText())
            Text(localizing: label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: 14)
        .accessibilityElement(children: .combine)
    }
}
