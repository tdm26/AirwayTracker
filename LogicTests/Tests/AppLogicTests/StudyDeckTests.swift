import XCTest
@testable import AppLogic

final class StudyDeckTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_131_600) // Dec 24, 2026, noon in Bangor
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }()

    private func card(_ id: String, _ q: String? = nil, _ a: String? = nil) -> StudyCard {
        StudyCard(id: id, question: q ?? "Term \(id)", answer: a ?? "Meaning \(id)")
    }

    /// Always gives the same order, so tests don't depend on luck.
    private struct Fixed: RandomNumberGenerator {
        var state: UInt64 = 42
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state
        }
    }

    // MARK: Schedule

    func testKnownCardWaitsLongerEachTime() {
        var p = StudySchedule.answered(nil, knewIt: true, now: now, calendar: calendar)
        XCTAssertEqual(p.box, 1)
        XCTAssertFalse(StudySchedule.isDue(p, now: now))
        let nextMorning = calendar.date(byAdding: .hour, value: 18, to: now)!
        XCTAssertTrue(StudySchedule.isDue(p, now: nextMorning))
        p = StudySchedule.answered(p, knewIt: true, now: nextMorning, calendar: calendar)
        XCTAssertEqual(p.box, 2)
        XCTAssertFalse(StudySchedule.isDue(p, now: calendar.date(byAdding: .day, value: 2, to: nextMorning)!))
    }

    func testSwipingTheSameCardTwiceInADayDoesNotSkipAhead() {
        let once = StudySchedule.answered(nil, knewIt: true, now: now, calendar: calendar)
        let twice = StudySchedule.answered(once, knewIt: true, now: now.addingTimeInterval(60), calendar: calendar)
        XCTAssertEqual(twice.box, once.box)
        XCTAssertEqual(twice.due, once.due)
        XCTAssertEqual(twice.timesSeen, 2)
    }

    func testMissedCardStartsOver() {
        let known = CardProgress(box: 5, due: now.addingTimeInterval(86_400), timesSeen: 9, timesMissed: 0)
        let p = StudySchedule.answered(known, knewIt: false, now: now, calendar: calendar)
        XCTAssertEqual(p.box, 0)
        XCTAssertEqual(p.timesMissed, 1)
        XCTAssertTrue(StudySchedule.isDue(p, now: now))
    }

    func testBoxStopsAtTheTop() {
        let top = CardProgress(box: 5, due: now, timesSeen: 9, timesMissed: 0)
        XCTAssertEqual(StudySchedule.answered(top, knewIt: true, now: now, calendar: calendar).box, 5)
    }

    func testOrderIsDueThenNewThenLater() {
        let progress = [
            "later": CardProgress(box: 2, due: now.addingTimeInterval(9_999), timesSeen: 1, timesMissed: 0),
            "due": CardProgress(box: 1, due: now.addingTimeInterval(-10), timesSeen: 1, timesMissed: 0)
        ]
        let ordered = StudySchedule.order([card("later"), card("new"), card("due")], progress: progress, now: now)
        XCTAssertEqual(ordered.map(\.id), ["due", "new", "later"])
    }

    func testMergeKeepsOrderAndUpdatesText() {
        let merged = StudySchedule.merge(current: [card("b"), card("a"), card("gone")],
                                         updated: [card("a", "New text"), card("b"), card("c")])
        XCTAssertEqual(merged.map(\.id), ["b", "a", "c"])
        XCTAssertEqual(merged[1].question, "New text")
    }

    // MARK: Quiz

    func testQuizHasFourDifferentChoicesWithTheRightOne() {
        var g = Fixed()
        let cards = (1...12).map { card("\($0)") } + [card("copy", "Term 1", "Meaning 1 again")]
        let quiz = QuizBuilder.make(from: cards, count: 10, using: &g)
        XCTAssertEqual(quiz.count, 10)
        XCTAssertEqual(Set(quiz.map(\.id)), Set((1...10).map(String.init)))
        for q in quiz {
            XCTAssertEqual(Set(q.choices).count, 4)
            XCTAssertEqual(q.choices[q.correctIndex], "Term \(q.id)")
        }
    }

    func testQuizNeedsFourCards() {
        var g = Fixed()
        XCTAssertEqual(QuizBuilder.make(from: [card("1"), card("2"), card("3")], count: 10, using: &g), [])
    }

    func testQuestionCardsAskForTheAnswerAndDoNotMixWithWords() {
        var g = Fixed()
        let cards = (1...4).map { card("q\($0)", "How many \($0)?", "Number \($0)") } + (1...4).map { card("w\($0)") }
        for q in QuizBuilder.make(from: cards, count: 8, using: &g) {
            let isQuestion = q.id.hasPrefix("q")
            XCTAssertEqual(q.prompt.hasSuffix("?"), isQuestion)
            XCTAssertTrue(q.choices.allSatisfy { $0.hasPrefix(isQuestion ? "Number" : "Term") })
        }
    }

    func testMeaningDoesNotGiveTheWordAway() {
        XCTAssertEqual(QuizBuilder.hiding("Ground Support Equipment (GSE)", in: "GSE is the department that repairs ground support equipment."),
                       "____ is the department that repairs ____.")
        XCTAssertEqual(QuizBuilder.hiding("FA", in: "A fast FA."), "A fast ____.")
        XCTAssertEqual(QuizBuilder.hiding("A/C", in: "An a/c."), "An ____.")
    }
}
