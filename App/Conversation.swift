import Foundation
import SwiftData

@Model
final class Conversation {
    var id: UUID
    var title: String
    var updated: Date
    @Relationship(deleteRule: .cascade, inverse: \Turn.chat) var turns: [Turn] = []

    init(prompt: String) {
        id = UUID()
        title = String(prompt.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(64))
        updated = .now
    }

    var ordered: [Turn] { turns.sorted { $0.position < $1.position } }

    // Keep complete pairs together when trimming the context for the free tier.
    func context(for current: Turn) -> [Message] {
        var result = [Message(role: "user", content: current.question)]
        var remaining = 8000 - current.question.utf8.count
        for turn in ordered.reversed() where turn.position < current.position && !turn.answer.isEmpty {
            remaining -= turn.question.utf8.count + turn.answer.utf8.count
            guard remaining >= 0 else { break }
            result.insert(contentsOf: [
                Message(role: "user", content: turn.question),
                Message(role: "assistant", content: turn.answer)
            ], at: 0)
        }
        return result
    }
}

@Model
final class Turn {
    var id: UUID
    var position: Int
    var question: String
    var answer: String
    var status: String
    var chat: Conversation?

    init(question: String, position: Int) {
        id = UUID()
        self.position = position
        self.question = question
        answer = ""
        status = "pending"
    }

    var error: ChatError? { ChatError(rawValue: status) }
}

@MainActor
struct History {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    init(_ container: ModelContainer) {
        self.container = container
    }

    func restore() throws -> Conversation? {
        // A pending turn from a previous process has no active network task.
        let pending = try context.fetch(FetchDescriptor<Turn>(predicate: #Predicate { $0.status == "pending" }))
        for turn in pending { turn.status = ChatError.interrupted.rawValue }
        if !pending.isEmpty { try context.save() }
        var latest = FetchDescriptor<Conversation>(sortBy: [SortDescriptor(\.updated, order: .reverse)])
        latest.fetchLimit = 1
        return try context.fetch(latest).first
    }

    func append(_ prompt: String, to conversation: Conversation?) -> (Conversation, Turn) {
        let chat = conversation ?? Conversation(prompt: prompt)
        if conversation == nil { context.insert(chat) }
        let turn = Turn(question: prompt, position: chat.turns.count)
        context.insert(turn)
        chat.turns.append(turn)
        return (chat, turn)
    }
}
