import Foundation
import Testing
@testable import DODO

@MainActor
@Test func searchShowsAllMatchingSubtasksOnceUnderTheirParent() {
    let task = TaskRecord(title: "Travel")
    task.subtasks = [Subtask(title: "Travel insurance", isComplete: true),
                     Subtask(title: "Pack"), Subtask(title: "Travel card")]
    #expect(TaskSearchResult(task, query: "travel")?.details == [.subtask("Travel insurance"), .subtask("Travel card")])
    #expect(TaskSearchResult(task, query: "pack")?.details == [.subtask("Pack")])
    #expect(TaskSearchResult(task, query: "")?.details == [])
}

@MainActor
@Test func searchUsesCurrentListAndAssignedTagOnly() {
    let task = TaskRecord(title: "Review")
    let list = TaskListRecord(name: "Projects")
    let tag = TaskTag(name: "Résumé")
    list.tags = [tag, TaskTag(name: "Unrelated")]
    task.list = list
    task.tagID = tag.id
    #expect(TaskSearchResult(task, query: "project")?.details == [.list("Projects")])
    #expect(TaskSearchResult(task, query: "resume")?.details == [.tag("Résumé")])
    #expect(TaskSearchResult(task, query: "Unrelated") == nil)
    task.move(to: nil)
    #expect(TaskSearchResult(task, query: "resume") == nil)
}

@MainActor
@Test func searchShowsRelevantNoteExcerptAndDecodedURLs() {
    let task = TaskRecord(title: "Plan")
    task.notes = String(repeating: "🌻", count: 60) + "\nPassport\n" + String(repeating: "x", count: 100)
    guard case .note(let text) = TaskSearchResult(task, query: "passport")?.details.first else {
        Issue.record("Missing note excerpt")
        return
    }
    #expect(text.contains("Passport") && text.hasPrefix("…") && text.hasSuffix("…"))
    #expect(!text.contains("\n"))
    task.link = URL(string: "https://example.com/New%20York")
    #expect(TaskSearchResult(task, query: "New York")?.details == [.link("https://example.com/New York")])
    #expect(TaskSearchResult(task, query: "example.com") != nil)
}
