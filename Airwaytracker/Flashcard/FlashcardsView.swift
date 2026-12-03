//
//  FlashcardsView.swift
//  Airwaytrack
//
//  Created by CodeU on 6/14/25.
//

import SwiftUI
import Firebase
import FirebaseAuth
import FirebaseFirestore

struct FlashcardsView: View {
    struct Flashcard: Identifiable {
        let id: String
        let question: String
        let answer: String
    }

    @State private var flashcards: [Flashcard] = []
    @State private var currentCardIndex = 0
    @State private var showAnswer = false
    @State private var cardOffset: CGSize = .zero
    @State private var swipeThreshold: CGFloat = 100
    @State private var liveFeedback: String? = nil
    @State private var feedbackColor: Color = .clear

    @State private var showTutorialPopup = false
    @State private var hasSeenTutorial = false
    @State private var dontShowAgainChecked = false

    @State private var isEditing = false
    @State private var navigateToAddCard = false
    @State private var flashcardAddedMessage: String? = nil
    @State private var messageColor: Color = .green

    @State private var reviewedFlashcards: [Flashcard] = []
    @State private var needsReviewFlashcards: [Flashcard] = []

    private var currentUser: User? {
        Auth.auth().currentUser
    }

    var body: some View {
        ZStack {
            // Full-screen background
            Color.white
                .ignoresSafeArea()

            VStack {
                // Header
                HStack {
                    Text("Flashcards")
                        .font(.system(size: 20, weight: .bold))
                    Spacer()
                    Text("\(flashcards.count) Total-Cards")
                        .font(.headline)
                        .foregroundColor(.gray)
                    HStack(spacing: 16) {
                        Button {
                            isEditing.toggle()
                        } label: {
                            Image(systemName: isEditing
                                  ? "checkmark.circle.fill"
                                  : "pencil.circle.fill")
                                .resizable()
                                .frame(width: 30, height: 30)
                                .foregroundColor(.orange)
                        }
                        Button {
                            navigateToAddCard = true
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .resizable()
                                .frame(width: 30, height: 30)
                                .foregroundColor(.blue)
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.top, 8)

                if let message = flashcardAddedMessage {
                    Text(message)
                        .font(.subheadline)
                        .foregroundColor(messageColor)
                        .transition(.slide)
                        .padding(.top, 4)
                }

                Spacer()

                // Card stack
                if flashcards.isEmpty {
                    Text("Loading...")
                        .foregroundColor(.gray)
                        .padding()
                } else {
                    ZStack {
                        VStack(spacing: 0) {
                            // Feedback banner
                            ZStack {
                                Rectangle()
                                    .fill(feedbackColor.opacity(liveFeedback == nil ? 0.1 : 0.7))
                                    .frame(height: 60)
                                    .cornerRadius(12, corners: [.topLeft, .topRight])
                                if let fb = liveFeedback {
                                    Text(fb)
                                        .font(.headline)
                                        .foregroundColor(.white)
                                }
                            }

                            VStack(spacing: 16) {
                                let card = flashcards[currentCardIndex]
                                Text(card.question)
                                    .font(.title)
                                    .foregroundColor(.black)
                                    .multilineTextAlignment(.center)
                                if showAnswer {
                                    Text(card.answer)
                                        .font(.title2)
                                        .foregroundColor(.green)
                                } else {
                                    Spacer().frame(height: 30)
                                }
                                if isEditing {
                                    HStack {
                                        Spacer()
                                        Button {
                                            deleteFlashcard(card)
                                        } label: {
                                            Image(systemName: "trash.fill")
                                                .foregroundColor(.red)
                                                .font(.title2)
                                                .padding()
                                                .background(Color.white)
                                                .clipShape(Circle())
                                                .shadow(radius: 2)
                                        }
                                    }
                                }
                            }
                            .padding()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color.white)
                        }
                        .frame(width: 330, height: 600)
                        .background(Color.white)
                        .cornerRadius(12)
                        .shadow(radius: 10)
                        .offset(cardOffset)
                        .gesture(cardDragGesture)
                        .gesture(cardDoubleTapGesture)
                    }
                    .padding(.horizontal, 20)
                }

                Spacer()

                // Action buttons
                HStack(spacing: 16) {
                    Button(showAnswer ? "Hide Answer" : "Show Answer") {
                        showAnswer.toggle()
                    }
                    .buttonStyle(PrimaryButtonStyle(background: .white, foreground: .black))

                    Button("Next Card") {
                        moveToNextCard()
                    }
                    .buttonStyle(PrimaryButtonStyle(background: .blue, foreground: .white))

                    if !reviewedFlashcards.isEmpty || !needsReviewFlashcards.isEmpty {
                        NavigationLink(
                            destination: FlashcardReviewSummaryView(
                                reviewedFlashcards: $reviewedFlashcards,
                                needsReviewFlashcards: $needsReviewFlashcards,
                                currentCardIndex: $currentCardIndex
                            )
                        ) {
                            Image(systemName: "list.bullet.rectangle")
                                .font(.headline)
                                .foregroundColor(.white)
                                .padding()
                                .background(Color.blue)
                                .cornerRadius(10)
                                .shadow(radius: 4)
                        }
                    }
                }
                .padding(.bottom, 16)
            }
            .padding(.horizontal)

            // Tutorial overlay
            if showTutorialPopup {
                TutorialOverlay(
                    dontShowAgainChecked: $dontShowAgainChecked,
                    onGotIt: {
                        if dontShowAgainChecked, let user = currentUser {
                            updateTutorialFlag(user: user)
                        }
                        showTutorialPopup = false
                    }
                )
            }

            // Hidden navigation link for adding a card
            NavigationLink(
                destination: AddFlashcardView { success in
                    if success {
                        flashcardAddedMessage = "Flashcard Added Successfully"
                        messageColor = .green
                        fetchFlashcards()
                    } else {
                        flashcardAddedMessage = "Failed to Add Flashcard"
                        messageColor = .red
                    }
                    navigateToAddCard = false
                },
                isActive: $navigateToAddCard
            ) {
                EmptyView()
            }
            .hidden()
        }
        .onAppear {
            fetchFlashcards()
            if let user = currentUser {
                checkIfUserHasSeenTutorial(user: user)
            }
        }
        .navigationTitle("Flashcards")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: – Gestures
    private var cardDragGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                cardOffset = value.translation
                if value.translation.width > 30 {
                    liveFeedback = "All set"; feedbackColor = .green
                } else if value.translation.width < -30 {
                    liveFeedback = "Requires further review"; feedbackColor = .red
                } else {
                    liveFeedback = nil; feedbackColor = .clear
                }
            }
            .onEnded { value in
                if abs(value.translation.width) > swipeThreshold {
                    let card = flashcards[currentCardIndex]
                    if value.translation.width > swipeThreshold {
                        reviewedFlashcards.append(card)
                    } else {
                        needsReviewFlashcards.append(card)
                    }
                    moveToNextCard()
                }
                cardOffset = .zero; liveFeedback = nil; feedbackColor = .clear
            }
    }

    private var cardDoubleTapGesture: some Gesture {
        TapGesture(count: 2).onEnded { moveToNextCard() }
    }

    // MARK: – Helpers
    private func moveToNextCard() {
        guard !flashcards.isEmpty else { return }
        currentCardIndex = (currentCardIndex + 1) % flashcards.count
        showAnswer = false
        cardOffset = .zero
    }

    private func fetchFlashcards() {
        guard let user = currentUser else { return }
        Firestore.firestore()
            .collection("users")
            .document(user.uid)
            .collection("flashcards")
            .addSnapshotListener { snapshot, error in
                guard let docs = snapshot?.documents else { return }
                flashcards = docs.map {
                    Flashcard(
                        id: $0.documentID,
                        question: $0["question"] as? String ?? "",
                        answer: $0["answer"] as? String ?? ""
                    )
                }
                currentCardIndex = 0
            }
    }

    private func deleteFlashcard(_ card: Flashcard) {
        guard let user = currentUser else { return }
        Firestore.firestore()
            .collection("users")
            .document(user.uid)
            .collection("flashcards")
            .document(card.id)
            .delete()
    }

    private func checkIfUserHasSeenTutorial(user: User) {
        let ref = Firestore.firestore().collection("users").document(user.uid)
        ref.getDocument { doc, _ in
            hasSeenTutorial = doc?.data()?["hasSeenTutorial"] as? Bool ?? false
            if !hasSeenTutorial { showTutorialPopup = true }
        }
    }

    private func updateTutorialFlag(user: User) {
        Firestore.firestore()
            .collection("users")
            .document(user.uid)
            .setData(["hasSeenTutorial": true], merge: true)
    }
}

// MARK: – Styles & Helpers

struct PrimaryButtonStyle: ButtonStyle {
    let background: Color, foreground: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundColor(foreground)
            .padding()
            .background(background)
            .cornerRadius(10)
            .shadow(radius: 4)
    }
}

struct TutorialOverlay: View {
    @Binding var dontShowAgainChecked: Bool
    var onGotIt: () -> Void

    var body: some View {
        Color.black.opacity(0.5)
            .ignoresSafeArea()
        VStack(spacing: 20) {
            Text("Welcome to Flashcards!")
                .font(.title2).bold()
            Text("""
Swipe right for "All set" or left for "Requires further review".
Double-tap to skip to the next card.
Tap "Show Answer" to view the answer.
""")
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            Toggle("Don't show again", isOn: $dontShowAgainChecked)
                .padding(.horizontal)
            Button("Got it!") {
                onGotIt()
            }
            .bold()
            .frame(maxWidth: .infinity)
            .padding()
            .background(Color.blue)
            .foregroundColor(.white)
            .cornerRadius(10)
        }
        .padding(40)
        .background(Color.white)
        .cornerRadius(20)
        .shadow(radius: 10)
    }
}

// Rounded‐corner extension
extension View {
    func cornerRadius(_ radius: CGFloat, corners: UIRectCorner) -> some View {
        clipShape(RoundedCorner(radius: radius, corners: corners))
    }
}

struct RoundedCorner: Shape {
    var radius: CGFloat = .infinity
    var corners: UIRectCorner = .allCorners
    func path(in rect: CGRect) -> Path {
        let UIPath = UIBezierPath(
            roundedRect: rect,
            byRoundingCorners: corners,
            cornerRadii: CGSize(width: radius, height: radius)
        )
        return Path(UIPath.cgPath)
    }
}

struct FlashcardsView_Previews: PreviewProvider {
    static var previews: some View {
        FlashcardsView()
    }
}
