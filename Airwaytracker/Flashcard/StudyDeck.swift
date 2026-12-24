//
//  StudyDeck.swift
//  Airwaytracker
//
//  How flashcards are studied: cards you know come back after longer and longer
//  breaks, cards you miss come back right away, and quizzes are made from your
//  own deck. Foundation only, so LogicTests can check it on any computer.
//

import Foundation

struct StudyCard: Identifiable, Equatable {
    let id: String
    let question: String
    let answer: String
}

/// How well you know one card.
struct CardProgress: Codable, Equatable {
    /// 0 = still learning ... 5 = known well.
    var box: Int
    /// When the card should come up again.
    var due: Date
    var timesSeen: Int
    var timesMissed: Int

    var isLearned: Bool { box >= 3 }
}

enum StudySchedule {
    /// Days until a card in each box comes back.
    static let daysByBox = [0, 1, 3, 7, 14, 30]

    static func answered(_ old: CardProgress?, knewIt: Bool, now: Date, calendar: Calendar = .current) -> CardProgress {
        let previous = old ?? CardProgress(box: 0, due: now, timesSeen: 0, timesMissed: 0)
        // Going through the deck twice in a day shouldn't make a card "known":
        // it only moves up once its break is over.
        let wasDue = previous.due <= now
        let box: Int
        if !knewIt {
            box = 0
        } else if wasDue {
            box = min(previous.box + 1, daysByBox.count - 1)
        } else {
            box = previous.box
        }
        let due: Date
        if !knewIt {
            due = now
        } else if wasDue {
            // Due from the start of that day, whatever time you study.
            let day = calendar.date(byAdding: .day, value: daysByBox[box], to: now) ?? now
            due = calendar.startOfDay(for: day)
        } else {
            due = previous.due
        }
        return CardProgress(
            box: box,
            due: due,
            timesSeen: previous.timesSeen + 1,
            timesMissed: previous.timesMissed + (knewIt ? 0 : 1)
        )
    }

    static func isDue(_ progress: CardProgress?, now: Date) -> Bool {
        guard let progress else { return true }
        return progress.due <= now
    }

    /// Cards you missed or that are due first, then new ones, then the rest by date.
    static func order(_ cards: [StudyCard], progress: [String: CardProgress], now: Date) -> [StudyCard] {
        func rank(_ card: StudyCard) -> (Int, Date) {
            guard let p = progress[card.id] else { return (1, .distantPast) }
            return p.due <= now ? (0, p.due) : (2, p.due)
        }
        return cards.enumerated()
            .sorted { a, b in
                let (ra, da) = rank(a.element), (rb, db) = rank(b.element)
                if ra != rb { return ra < rb }
                if da != db { return da < db }
                return a.offset < b.offset
            }
            .map(\.element)
    }

    /// The deck changed while studying: keep the cards in the order they were,
    /// update their text, drop deleted ones and add new ones at the end.
    static func merge(current: [StudyCard], updated: [StudyCard]) -> [StudyCard] {
        let byID = Dictionary(updated.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let known = Set(current.map(\.id))
        return current.compactMap { byID[$0.id] } + updated.filter { !known.contains($0.id) }
    }
}

// MARK: - Quiz

struct QuizQuestion: Identifiable, Equatable {
    /// The card it's about.
    let id: String
    let prompt: String
    let choices: [String]
    let correctIndex: Int
}

enum QuizBuilder {
    static let choiceCount = 4

    /// Up to `count` multiple-choice questions. Empty when the deck has fewer
    /// than four different cards.
    static func make<R: RandomNumberGenerator>(
        from cards: [StudyCard],
        count: Int,
        using generator: inout R
    ) -> [QuizQuestion] {
        let usable = cards.filter { !$0.question.isEmpty && !$0.answer.isEmpty }
        var result: [QuizQuestion] = []
        // Keep the given order for who gets asked (due cards first), mix the asking.
        for card in usable where result.count < count {
            // "What is ...?" cards: show the question, pick the answer.
            // Word cards ("Chocks"): show the meaning, pick the word.
            let isQuestion = asksSomething(card)
            let right = isQuestion ? card.answer : card.question
            var seen: Set<String> = [normalized(right)]
            let wrong = usable
                .filter { $0.id != card.id && asksSomething($0) == isQuestion }
                .map { isQuestion ? $0.answer : $0.question }
                .shuffled(using: &generator)
                .filter { seen.insert(normalized($0)).inserted }
                .prefix(choiceCount - 1)
            guard wrong.count == choiceCount - 1 else { continue }

            let choices = (wrong + [right]).shuffled(using: &generator)
            result.append(QuizQuestion(
                id: card.id,
                prompt: isQuestion ? card.question : hiding(card.question, in: card.answer),
                choices: choices,
                correctIndex: choices.firstIndex(of: right) ?? 0
            ))
        }
        return result.shuffled(using: &generator)
    }

    private static func asksSomething(_ card: StudyCard) -> Bool {
        card.question.trimmingCharacters(in: .whitespaces).hasSuffix("?")
    }

    private static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Blanks out the word itself, so "Ground Power Unit (GPU)" isn't given away
    /// by its own meaning.
    static func hiding(_ term: String, in meaning: String) -> String {
        var names = [term]
        if let open = term.firstIndex(of: "("), let close = term.lastIndex(of: ")"), open < close {
            names.append(String(term[..<open]))
            names.append(String(term[term.index(after: open)..<close]))
        }
        var text = meaning
        for name in names.map({ $0.trimmingCharacters(in: .whitespaces) }).sorted(by: { $0.count > $1.count })
        where name.count >= 2 {
            let pattern = "(?<![A-Za-z0-9])" + NSRegularExpression.escapedPattern(for: name) + "(?![A-Za-z0-9])"
            text = text.replacingOccurrences(of: pattern, with: "____", options: [.regularExpression, .caseInsensitive])
        }
        return text
    }
}
