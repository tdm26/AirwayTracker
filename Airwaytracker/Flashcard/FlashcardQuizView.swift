//
//  FlashcardQuizView.swift
//  Airwaytracker
//
//  A short multiple-choice quiz made from your own deck. Cards that are due
//  come first, and every answer counts toward when a card comes back.
//

import SwiftUI

struct FlashcardQuizView: View {
    /// The deck, most urgent cards first.
    let cards: [StudyCard]

    @Environment(\.dismiss) private var dismiss
    @State private var questions: [QuizQuestion] = []
    @State private var index = 0
    @State private var picked: Int?
    @State private var missed: [QuizQuestion] = []
    @State private var isPrepared = false

    private static let length = 10

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                if !isPrepared {
                    Color.clear
                } else if questions.isEmpty {
                    EmptyStateView(
                        systemImage: "questionmark.square.dashed",
                        title: "Not enough cards yet",
                        message: "A quiz needs at least four different cards."
                    )
                } else if questions.indices.contains(index) {
                    questionView(questions[index])
                } else {
                    resultView
                }
            }
            .navigationTitle("Quiz")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .onAppear {
            if !isPrepared { startOver() }
        }
    }

    private func startOver() {
        var generator = SystemRandomNumberGenerator()
        let progress = StudyProgressStore.shared.progress
        questions = QuizBuilder.make(
            from: StudySchedule.order(cards.shuffled(), progress: progress, now: Date()),
            count: Self.length,
            using: &generator
        )
        index = 0
        picked = nil
        missed = []
        isPrepared = true
    }

    // MARK: Question

    private func questionView(_ question: QuizQuestion) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ProgressView(value: Double(index + 1), total: Double(questions.count))
                    .tint(AppTheme.accent)
                Text("Question \(index + 1) of \(questions.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.secondaryText)

                Text(verbatim: question.prompt)
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard()

                ForEach(question.choices.indices, id: \.self) { choice in
                    choiceButton(question, choice: choice)
                }

                if picked != nil {
                    Button(index + 1 < questions.count ? "Next question" : "See your score") {
                        picked = nil
                        index += 1
                    }
                    .buttonStyle(.appPrimary)
                }
            }
            .padding(AppTheme.screenPadding)
        }
        // Start each question at the top.
        .id(question.id)
    }

    private func choiceButton(_ question: QuizQuestion, choice: Int) -> some View {
        let isRight = choice == question.correctIndex
        let color: Color? = {
            guard let picked else { return nil }
            if isRight { return AppTheme.positive }
            return choice == picked ? AppTheme.danger : nil
        }()
        return Button {
            guard picked == nil else { return }
            picked = choice
            if isRight {
                Haptics.success()
            } else {
                Haptics.error()
                missed.append(question)
            }
            StudyProgressStore.shared.record(cardID: question.id, knewIt: isRight)
        } label: {
            HStack(spacing: 10) {
                Text(verbatim: question.choices[choice])
                    .font(.body.weight(.medium))
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(AppTheme.primaryText)
                Spacer(minLength: 0)
                if let color {
                    Image(systemName: isRight ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(color)
                        .accessibilityLabel(isRight ? "Right answer" : "Wrong answer")
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
            .background((color ?? AppTheme.accent).opacity(color == nil ? 0.08 : 0.18),
                        in: RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Result

    private var resultView: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 6) {
                    Text(verbatim: "\(questions.count - missed.count)/\(questions.count)")
                        .font(AppTheme.Typography.display)
                        .foregroundStyle(AppTheme.primaryText)
                    Text(missed.isEmpty ? "Perfect score" : "The ones you missed will come back first.")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.secondaryText)
                }
                .frame(maxWidth: .infinity)
                .glassCard()

                ForEach(missed) { question in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: question.choices[question.correctIndex])
                            .font(.headline)
                            .foregroundStyle(AppTheme.primaryText)
                        Text(verbatim: question.prompt)
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard(padding: 14)
                }

                Button("New quiz") { startOver() }
                    .buttonStyle(.appPrimary)
            }
            .padding(AppTheme.screenPadding)
        }
    }
}
