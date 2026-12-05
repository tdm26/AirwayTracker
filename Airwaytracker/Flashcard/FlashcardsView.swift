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

    @State private var isLoading = true
    @State private var loadError: String?
    @State private var flashcardsListener: ListenerRegistration?

    private var currentUser: User? {
        Auth.auth().currentUser
    }

    var body: some View {
        ZStack {
            // Full-screen background (adapts to Dark Mode; the card itself stays white)
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            VStack {
                // Header
                HStack {
                    Text("Flashcards")
                        .font(.title3.bold())
                    Spacer()
                    // "1 card" / "5 cards": the plural forms live in Localizable.xcstrings.
                    Text("\(flashcards.count) cards")
                        .font(.headline)
                        .foregroundColor(.secondary)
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
                        .accessibilityLabel(isEditing ? "Done editing" : "Edit flashcards")
                        Button {
                            navigateToAddCard = true
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .resizable()
                                .frame(width: 30, height: 30)
                                .foregroundColor(.blue)
                        }
                        .accessibilityLabel("Add flashcard")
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
                    // Previously this said "Loading..." forever when the deck was empty,
                    // the user was signed out, or Firestore returned an error.
                    VStack(spacing: 12) {
                        if isLoading {
                            ProgressView()
                            Text("Loading…")
                                .foregroundColor(.secondary)
                        } else if let loadError {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.title)
                                .foregroundColor(.orange)
                            Text(loadError)
                                .multilineTextAlignment(.center)
                                .foregroundColor(.secondary)
                        } else {
                            Image(systemName: "rectangle.stack.badge.plus")
                                .font(.largeTitle)
                                .foregroundColor(.secondary)
                            Text("No flashcards yet")
                                .font(.headline)
                            Text("Tap + to add your first card.")
                                .foregroundColor(.secondary)
                        }
                    }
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
                                let card = flashcards[min(currentCardIndex, flashcards.count - 1)]
                                Text(card.question)
                                    .font(.title)
                                    .foregroundColor(.black)
                                    .multilineTextAlignment(.center)
                                    .minimumScaleFactor(0.6)
                                if showAnswer {
                                    Text(card.answer)
                                        .font(.title2)
                                        .foregroundColor(.green)
                                        .multilineTextAlignment(.center)
                                        .minimumScaleFactor(0.6)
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
                                        .accessibilityLabel("Delete flashcard")
                                    }
                                }
                            }
                            .padding()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color.white)
                        }
                        // A fixed 330x600 card overflowed smaller iPhones (SE / mini) and
                        // pushed the buttons off screen. Size to the available space instead.
                        .frame(maxWidth: 360, maxHeight: 600)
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
                .disabled(flashcards.isEmpty)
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
                        // The snapshot listener already picks up the new card.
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
        .onDisappear {
            flashcardsListener?.remove()
            flashcardsListener = nil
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
                if abs(value.translation.width) > swipeThreshold,
                   flashcards.indices.contains(currentCardIndex) {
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

    /// Attaches one Firestore listener for the deck. This used to add a new
    /// listener on every appear (and after every add), so listeners piled up and
    /// each update reset the deck to the first card several times.
    private func fetchFlashcards() {
        guard flashcardsListener == nil else { return }
        guard let user = currentUser else {
            isLoading = false
            loadError = "Sign in to see your flashcards."
            return
        }
        isLoading = true
        loadError = nil
        flashcardsListener = Firestore.firestore()
            .collection("users")
            .document(user.uid)
            .collection("flashcards")
            .addSnapshotListener { snapshot, error in
                isLoading = false
                guard let docs = snapshot?.documents else {
                    loadError = "Couldn't load flashcards. \(error?.localizedDescription ?? "")"
                    return
                }
                loadError = nil
                let previousID = flashcards.indices.contains(currentCardIndex)
                    ? flashcards[currentCardIndex].id
                    : nil
                flashcards = docs.map {
                    Flashcard(
                        id: $0.documentID,
                        question: $0["question"] as? String ?? "",
                        answer: $0["answer"] as? String ?? ""
                    )
                }
                // Stay on the same card when the deck changes (e.g. after adding one).
                currentCardIndex = previousID
                    .flatMap { id in flashcards.firstIndex { $0.id == id } } ?? 0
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
        ZStack {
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
        // Adaptive so the dialog text stays readable in Dark Mode.
        .background(Color(.systemBackground))
        .cornerRadius(20)
        .shadow(radius: 10)
        .padding(.horizontal, 24)
        }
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
