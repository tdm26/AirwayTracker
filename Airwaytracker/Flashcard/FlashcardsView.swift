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
    typealias Flashcard = StudyCard

    @ObservedObject private var study = StudyProgressStore.shared
    @State private var showQuiz = false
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
            AppBackground()

            VStack {
                // Header
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Flashcards")
                            .font(AppTheme.Typography.title)
                            .foregroundStyle(AppTheme.primaryText)
                        // "1 card" / "5 cards": the plural forms live in Localizable.xcstrings.
                        Text("\(flashcards.count) cards")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.secondaryText)
                            .contentTransition(.numericText())
                        if !flashcards.isEmpty {
                            Text(dueCount == 0 ? "All caught up for today" : "\(dueCount) to study today")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(dueCount == 0 ? AppTheme.positive : AppTheme.accent)
                        }
                    }
                    Spacer()
                    HStack(spacing: 12) {
                        Button {
                            Haptics.tap()
                            showQuiz = true
                        } label: {
                            Image(systemName: "questionmark.circle.fill")
                                .resizable()
                                .frame(width: 32, height: 32)
                                .symbolRenderingMode(.hierarchical)
                                .foregroundStyle(AppTheme.positive)
                        }
                        .accessibilityLabel("Take a quiz")
                        .disabled(flashcards.count < QuizBuilder.choiceCount)
                        Button {
                            Haptics.tap()
                            isEditing.toggle()
                        } label: {
                            Image(systemName: isEditing
                                  ? "checkmark.circle.fill"
                                  : "pencil.circle.fill")
                                .resizable()
                                .frame(width: 32, height: 32)
                                .symbolRenderingMode(.hierarchical)
                                .foregroundStyle(AppTheme.warning)
                        }
                        .accessibilityLabel(isEditing ? "Done editing" : "Edit flashcards")
                        Button {
                            navigateToAddCard = true
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .resizable()
                                .frame(width: 32, height: 32)
                                .symbolRenderingMode(.hierarchical)
                                .foregroundStyle(AppTheme.accent)
                        }
                        .accessibilityLabel("Add flashcard")
                    }
                }
                .padding(.horizontal)
                .padding(.top, 8)

                // Progress through the deck.
                if !flashcards.isEmpty {
                    ProgressView(value: Double(min(currentCardIndex, flashcards.count - 1) + 1), total: Double(flashcards.count))
                        .tint(AppTheme.accent)
                        .padding(.horizontal)
                        .animation(AppTheme.Motion.spring, value: currentCardIndex)
                        .accessibilityLabel("Card \(min(currentCardIndex, flashcards.count - 1) + 1) of \(flashcards.count)")
                }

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
                    Group {
                        if isLoading {
                            LoadingStateView(message: "Loading your cards…")
                        } else if let loadError {
                            ErrorStateView(
                                title: "Couldn't load your cards",
                                message: loadError,
                                retry: retryLoading
                            )
                        } else {
                            EmptyStateView(
                                systemImage: "rectangle.stack.badge.plus",
                                title: "No flashcards yet",
                                message: "Make cards for airport codes, aircraft types or anything you want to learn.",
                                actionTitle: "Add a Card",
                                action: { navigateToAddCard = true }
                            )
                        }
                    }
                    .frame(maxHeight: 420)
                } else {
                    ZStack {
                        VStack(spacing: 0) {
                            // Feedback banner
                            ZStack {
                                Rectangle()
                                    .fill(liveFeedback == nil ? AppTheme.accent.opacity(0.10) : feedbackColor.opacity(0.85))
                                    .frame(height: 60)
                                if let fb = liveFeedback {
                                    Label(fb, systemImage: feedbackColor == AppTheme.positive ? "checkmark.circle.fill" : "arrow.counterclockwise.circle.fill")
                                        .font(.headline)
                                        .foregroundColor(.white)
                                } else {
                                    Text("Card \(min(currentCardIndex, flashcards.count - 1) + 1) of \(flashcards.count)")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(AppTheme.secondaryText)
                                }
                            }

                            VStack(spacing: 16) {
                                let card = flashcards[min(currentCardIndex, flashcards.count - 1)]
                                Text(card.question)
                                    .font(.system(.title, design: .rounded, weight: .bold))
                                    .foregroundStyle(AppTheme.primaryText)
                                    .multilineTextAlignment(.center)
                                    .minimumScaleFactor(0.6)
                                if showAnswer {
                                    Text(card.answer)
                                        .font(.system(.title2, design: .rounded, weight: .semibold))
                                        .foregroundStyle(AppTheme.positive)
                                        .multilineTextAlignment(.center)
                                        .minimumScaleFactor(0.6)
                                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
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
                                                .foregroundStyle(AppTheme.danger)
                                                .font(.title2)
                                                .padding()
                                                .background(AppTheme.danger.opacity(0.12), in: Circle())
                                        }
                                        .accessibilityLabel("Delete flashcard")
                                    }
                                }
                            }
                            .padding()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        // A fixed 330x600 card overflowed smaller iPhones (SE / mini) and
                        // pushed the buttons off screen. Size to the available space instead.
                        .frame(maxWidth: 360, maxHeight: 600)
                        .background(AppTheme.elevatedFill)
                        .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.hero, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: AppTheme.Radius.hero, style: .continuous)
                                .stroke(AppTheme.cardStroke, lineWidth: 1)
                        )
                        .shadow(color: Color.black.opacity(0.15), radius: 16, x: 0, y: 8)
                        // Tilts a little as you drag, like a real card.
                        .rotationEffect(.degrees(Double(cardOffset.width) / 25))
                        .offset(cardOffset)
                        .animation(AppTheme.Motion.spring, value: showAnswer)
                        .gesture(cardDragGesture)
                        .gesture(cardDoubleTapGesture)
                    }
                    .padding(.horizontal, 20)
                }

                Spacer()

                // Action buttons
                HStack(spacing: 12) {
                    Button(showAnswer ? "Hide Answer" : "Show Answer") {
                        Haptics.tap()
                        showAnswer.toggle()
                    }
                    .buttonStyle(SecondaryButtonStyle())

                    Button("Next Card") {
                        Haptics.selection()
                        moveToNextCard()
                    }
                    .buttonStyle(PrimaryButtonStyle())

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
                                .foregroundStyle(AppTheme.accent)
                                .frame(width: 50, height: 50)
                                .background(AppTheme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous))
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
                        messageColor = AppTheme.positive
                        Haptics.success()
                        // The snapshot listener already picks up the new card.
                    } else {
                        flashcardAddedMessage = "Failed to Add Flashcard"
                        messageColor = AppTheme.danger
                        Haptics.error()
                    }
                    navigateToAddCard = false
                },
                isActive: $navigateToAddCard
            ) {
                EmptyView()
            }
            .hidden()
        }
        .sheet(isPresented: $showQuiz) {
            FlashcardQuizView(cards: flashcards)
        }
        .task(id: flashcardAddedMessage) {
            // The "added" note used to stay on screen for good.
            guard flashcardAddedMessage != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { flashcardAddedMessage = nil }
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
                    liveFeedback = "All set"; feedbackColor = AppTheme.positive
                } else if value.translation.width < -30 {
                    liveFeedback = "Requires further review"; feedbackColor = AppTheme.warning
                } else {
                    liveFeedback = nil; feedbackColor = .clear
                }
            }
            .onEnded { value in
                if abs(value.translation.width) > swipeThreshold,
                   flashcards.indices.contains(currentCardIndex) {
                    let card = flashcards[currentCardIndex]
                    // A card you swipe again moves to its new list instead of
                    // being listed twice.
                    reviewedFlashcards.removeAll { $0.id == card.id }
                    needsReviewFlashcards.removeAll { $0.id == card.id }
                    let knewIt = value.translation.width > swipeThreshold
                    study.record(cardID: card.id, knewIt: knewIt)
                    if knewIt {
                        reviewedFlashcards.append(card)
                        Haptics.success()
                    } else {
                        needsReviewFlashcards.append(card)
                        Haptics.warning()
                    }
                    moveToNextCard()
                }
                withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) {
                    cardOffset = .zero
                }
                liveFeedback = nil; feedbackColor = .clear
            }
    }

    private var cardDoubleTapGesture: some Gesture {
        TapGesture(count: 2).onEnded { moveToNextCard() }
    }

    // MARK: – Helpers
    private func retryLoading() {
        flashcardsListener?.remove()
        flashcardsListener = nil
        fetchFlashcards()
    }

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
        study.open(userID: user.uid)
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
                let updated = docs.map {
                    Flashcard(
                        id: $0.documentID,
                        question: $0["question"] as? String ?? "",
                        answer: $0["answer"] as? String ?? ""
                    )
                }
                // Firestore calls back on the main thread.
                let savedProgress = MainActor.assumeIsolated { StudyProgressStore.shared.progress }
                // Cards that are due come first; after that the order holds
                // still while you study.
                flashcards = flashcards.isEmpty
                    ? StudySchedule.order(updated, progress: savedProgress, now: Date())
                    : StudySchedule.merge(current: flashcards, updated: updated)
                // Stay on the same card when the deck changes (e.g. after adding one).
                currentCardIndex = previousID
                    .flatMap { id in flashcards.firstIndex { $0.id == id } } ?? 0
            }
    }

    private var dueCount: Int {
        let now = Date()
        return flashcards.filter { StudySchedule.isDue(study.progress[$0.id], now: now) }.count
    }

    private func deleteFlashcard(_ card: Flashcard) {
        guard let user = currentUser else { return }
        study.remove(cardID: card.id)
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
            .buttonStyle(PrimaryButtonStyle())
        }
        .padding(32)
        // Adaptive so the dialog text stays readable in Dark Mode.
        .background(AppTheme.elevatedFill, in: RoundedRectangle(cornerRadius: AppTheme.Radius.hero, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 20, x: 0, y: 10)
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
