//
//  AddFlashcardView.swift
//  Airwaytrack
//
//  Created by CodeU on 6/14/25.
//

import SwiftUI
import Firebase
import FirebaseAuth
import FirebaseFirestore

struct AddFlashcardView: View {
    var onSave: (Bool) -> Void
    @Environment(\.dismiss) var dismiss
    @State private var question = ""
    @State private var answer = ""
    @State private var isSaving = false
    @State private var loadingMessage = ""
    
    @AppStorage("flashcardsUploaded") private var flashcardsUploaded: Bool = false // Make sure the default is set to false
    var body: some View {
        VStack(spacing: 20) {
            VStack(alignment: .leading, spacing: AppTheme.Spacing.m) {
                Text("Question")
                    .font(AppTheme.Typography.eyebrow)
                    .foregroundStyle(AppTheme.secondaryText)
                TextField("e.g. What is BGR's longest runway?", text: $question)
                    .padding(12)
                    .background(AppTheme.subtleFill, in: RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous))

                Text("Answer")
                    .font(AppTheme.Typography.eyebrow)
                    .foregroundStyle(AppTheme.secondaryText)
                    .padding(.top, 4)
                // Answers are often a sentence or two, so let the field grow.
                TextField("Type the answer", text: $answer, axis: .vertical)
                    .lineLimit(2...6)
                    .padding(12)
                    .background(AppTheme.subtleFill, in: RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous))
            }
            .glassCard()

            Button(action: saveFlashcard) {
                Label("Save Card", systemImage: "checkmark")
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!canSave)

            Spacer()

            if !flashcardsUploaded {
                Button {
                    // Only mark as done if the upload could actually start (user signed in).
                    flashcardsUploaded = uploadTrainingFlashcards()
                } label: {
                    Label("Add Training Flashcards", systemImage: "square.stack.3d.down.right.fill")
                }
                .buttonStyle(SecondaryButtonStyle(color: AppTheme.warning))
                .padding(.bottom)
            }

            #if DEBUG
            // Developer-only: was visible to every user as a big red button.
            Button("Reset Upload Flag") {
                flashcardsUploaded = false
            }
            .padding()
            .background(Color.red)
            .foregroundColor(.white)
            .cornerRadius(12)
            #endif
        }
        
        .padding()
        .background(AppBackground())
        .navigationTitle("Add Flashcard")
        .overlay(
            isSaving ?
            VStack {
                ProgressView(loadingMessage)
                    .progressViewStyle(CircularProgressViewStyle())
                    .padding()
            }
            : nil
        )
    }

    private var trimmedQuestion: String { question.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedAnswer: String { answer.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Whitespace-only questions/answers used to be accepted and saved as blank cards.
    private var canSave: Bool {
        !trimmedQuestion.isEmpty && !trimmedAnswer.isEmpty && !isSaving
    }

    private func saveFlashcard() {
        guard canSave else { return }
        isSaving = true
        loadingMessage = "Adding Flashcard to Deck..."

        guard let user = Auth.auth().currentUser else {
            isSaving = false
            onSave(false)

            return
        }

        let db = Firestore.firestore()
        let data = ["question": trimmedQuestion, "answer": trimmedAnswer]

        db.collection("users")
            .document(user.uid)
            .collection("flashcards")
            .addDocument(data: data) { error in
                DispatchQueue.main.async {
                    isSaving = false
                    if let error = error {
                        print("Error adding flashcard: \(error.localizedDescription)")
                        onSave(false)
                    } else {
                        onSave(true)
                    }
                    dismiss()
                }
            }
    }
}

struct AddFlashcardView_Previews: PreviewProvider {
    static var previews: some View {
        AddFlashcardView { _ in }
    }
}
