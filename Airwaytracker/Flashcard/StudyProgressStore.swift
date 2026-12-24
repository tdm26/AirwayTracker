//
//  StudyProgressStore.swift
//  Airwaytracker
//
//  Remembers how well you know each flashcard, on this phone, per account.
//

import Foundation

@MainActor
final class StudyProgressStore: ObservableObject {
    static let shared = StudyProgressStore()

    @Published private(set) var progress: [String: CardProgress] = [:]
    private var key: String?

    private init() {}

    /// Load the signed-in account's progress. Safe to call repeatedly.
    func open(userID: String) {
        let newKey = "flashcards.progress.v1.\(userID)"
        guard key != newKey else { return }
        key = newKey
        progress = UserDefaults.standard.data(forKey: newKey)
            .flatMap { try? JSONDecoder().decode([String: CardProgress].self, from: $0) } ?? [:]
    }

    func record(cardID: String, knewIt: Bool, now: Date = Date()) {
        progress[cardID] = StudySchedule.answered(progress[cardID], knewIt: knewIt, now: now)
        save()
    }

    /// Forget a deleted card.
    func remove(cardID: String) {
        guard progress.removeValue(forKey: cardID) != nil else { return }
        save()
    }

    private func save() {
        guard let key, let data = try? JSONEncoder().encode(progress) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
