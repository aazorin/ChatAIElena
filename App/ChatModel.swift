import Foundation
import Observation

@MainActor @Observable
final class ChatModel {
    private let history: History
    private let service: any ChatService
    private(set) var selected: Conversation?
    private(set) var active: Turn?
    var storageProblem = false
    var draft = ""
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var generation: UUID?
    @ObservationIgnored private var drafts: [UUID: String] = [:]
    private let newChatID = UUID()

    init(history: History, service: any ChatService) throws {
        self.history = history
        self.service = service
        selected = try history.restore()
    }

    func select(_ chat: Conversation?) {
        if let chat, selected?.id == chat.id { return }
        stop()
        drafts[selected?.id ?? newChatID] = draft
        selected = chat
        draft = drafts[chat?.id ?? newChatID] ?? ""
    }

    func send() {
        let prompt = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard active == nil, !prompt.isEmpty else { return }
        drafts[selected?.id ?? newChatID] = nil
        draft = ""
        let (chat, turn) = history.append(prompt, to: selected)
        selected = chat
        start(turn, in: chat)
    }

    func retry() {
        guard active == nil, let chat = selected, let turn = chat.ordered.last,
              turn.error != nil || turn.status == "stopped" else { return }
        start(turn, in: chat)
    }

    func save() {
        do { try history.context.save() }
        catch { storageProblem = true }
    }

    func stop() {
        guard let active else { return }
        generation = nil
        worker?.cancel()
        worker = nil
        self.active = nil
        active.status = "stopped"
        save()
    }

    private func start(_ turn: Turn, in chat: Conversation) {
        let token = UUID()
        generation = token
        active = turn
        chat.updated = .now
        turn.status = "pending"
        turn.answer = ""
        save()
        let messages = chat.context(for: turn)
        worker = Task { [weak self, service] in
            var lastSave = ContinuousClock.now
            do {
                try Task.checkCancellation()
                for try await chunk in service.stream(messages) {
                    guard let self, self.generation == token, !Task.isCancelled else { return }
                    turn.answer += chunk
                    if lastSave.duration(to: .now) > .seconds(1) {
                        self.save()
                        lastSave = .now
                    }
                }
                guard self?.generation == token else { return }
                if turn.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    throw ChatError.interrupted
                }
                turn.status = "complete"
            } catch {
                guard self?.generation == token else { return }
                turn.status = ChatError.classify(error).rawValue
            }
            self?.generation = nil
            self?.worker = nil
            self?.active = nil
            self?.save()
        }
    }
}
