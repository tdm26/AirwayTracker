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
            Text("Add New Flashcard")
                .font(.title)
                .bold()

            TextField("Enter question", text: $question)
                .textFieldStyle(RoundedBorderTextFieldStyle())
                .padding(.horizontal)

            TextField("Enter answer", text: $answer)
                .textFieldStyle(RoundedBorderTextFieldStyle())
                .padding(.horizontal)

            Button(action: saveFlashcard) {
                Text("Save")
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background((question.isEmpty || answer.isEmpty || isSaving) ? Color.gray : Color.blue)
                    .foregroundColor(.white)
                    .cornerRadius(10)
                    .padding(.horizontal)
            }
            .disabled(question.isEmpty || answer.isEmpty || isSaving)

            Spacer()
            // 🧪 Temporary button for uploading training flashcards
                       if !flashcardsUploaded {
                           Button("Upload Training Flashcards") {
                               uploadTrainingFlashcards()
                               flashcardsUploaded = true
                           }
                           .padding()
                           .background(Color.orange)
                           .foregroundColor(.white)
                           .cornerRadius(12)
                           .padding(.bottom)
                       }
            // 🔁 Reset Button (for development or re-uploading)
                       Button("Reset Upload Flag") {
                           flashcardsUploaded = false
                       }
                       .padding()
                       .background(Color.red)
                       .foregroundColor(.white)
                       .cornerRadius(12)
        }
        
        .padding()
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

    private func saveFlashcard() {
        guard !isSaving else { return }
        isSaving = true
        loadingMessage = "Adding Flashcard to Deck..."

        guard let user = Auth.auth().currentUser else {
            isSaving = false
            onSave(false)

            return
        }

        let db = Firestore.firestore()
        let data = ["question": question, "answer": answer]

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
