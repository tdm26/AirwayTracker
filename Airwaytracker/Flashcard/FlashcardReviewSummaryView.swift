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
        VStack(spacing: 20) {
            Text("Review Summary")
                .font(.largeTitle)
                .padding(.top)

            List {
                if !reviewedFlashcards.isEmpty {
                    Section(header: Text("All Set")) {
                        ForEach(reviewedFlashcards) { card in
                            VStack(alignment: .leading) {
                                Text(card.question)
                                    .font(.headline)
                                Text(card.answer)
                                    .font(.subheadline)
                                    .foregroundColor(.gray)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                if !needsReviewFlashcards.isEmpty {
                    Section(header: Text("Needs Review")) {
                        ForEach(needsReviewFlashcards) { card in
                            VStack(alignment: .leading) {
                                Text(card.question)
                                    .font(.headline)
                                Text(card.answer)
                                    .font(.subheadline)
                                    .foregroundColor(.gray)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }

            Button(action: {
                // Reset the review summary only if desired by the user
                reviewedFlashcards.removeAll()
                needsReviewFlashcards.removeAll()
                // Don't reset currentCardIndex unless explicitly requested (optional)
            }) {
                Text("Reset Summary")
                    .bold()
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.red)
                    .foregroundColor(.white)
                    .cornerRadius(12)
                    .padding(.horizontal)
            }

            Spacer()
        }
        .navigationTitle("Summary")
        .navigationBarTitleDisplayMode(.inline)
    }
}
