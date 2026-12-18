import XCTest
import SwiftData
@testable import ChatAIElena

private final class Controlled: ChatService, Sendable {
    let channel = AsyncStream<AsyncThrowingStream<String, Error>.Continuation>.makeStream()
    func stream(_ messages: [Message]) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { channel.continuation.yield($0) }
    }
}

@MainActor
final class ChatTests: XCTestCase {
    private func make(_ service: any ChatService, url: URL? = nil) throws -> ChatModel {
        let config = url.map { ModelConfiguration(url: $0) } ?? ModelConfiguration(isStoredInMemoryOnly: true)
        let store = try ModelContainer(for: Conversation.self, Turn.self, configurations: config)
        return try ChatModel(history: History(store), service: service)
    }

    private func wait(_ predicate: () -> Bool) async throws {
        for _ in 0..<200 {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw WaitTimeout.expired
    }

    private enum WaitTimeout: Error { case expired }

    func testStopBeforeFirstThenLateDataDuringRetry() async throws {
        let service = Controlled()
        var streams = service.channel.stream.makeAsyncIterator()
        let model = try make(service)
        model.draft = " \n "
        model.send()
        XCTAssertNil(model.selected)
        model.draft = "First"
        model.send()
        let first = await streams.next()
        model.stop()
        XCTAssertNil(model.active)
        XCTAssertEqual(model.selected?.ordered.last?.status, "stopped")
        model.retry()
        let second = await streams.next()
        first?.yield("late")
        first?.finish()
        second?.yield("ok")
        second?.finish()
        try await wait { model.active == nil }
        XCTAssertEqual(model.selected?.ordered.map(\.answer), ["ok"])
    }

    func testStopMidStreamSwitchAndPersist() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "chat.store")
        let service = Controlled()
        var streams = service.channel.stream.makeAsyncIterator()
        do {
            let model = try make(service, url: url)
            model.draft = "  One "
            model.send()
            let first = await streams.next()
            first?.yield("A")
            try await wait { model.active?.answer == "A" }
            first?.yield("Б")
            try await wait { model.active?.answer == "AБ" }
            model.select(nil)
            first?.yield("late")
            first?.finish()
            model.draft = "Two"
            model.send()
            let second = await streams.next()
            second?.yield("B")
            second?.finish()
            try await wait { model.active == nil }
            model.draft = "Three"
            model.send()
            let third = await streams.next()
            third?.yield("C")
            third?.finish()
            try await wait { model.active == nil }
            XCTAssertFalse(model.storageProblem)
        }
        let reopened = try make(service, url: url)
        let chat = try XCTUnwrap(reopened.selected)
        XCTAssertEqual(chat.ordered.map(\.question), ["Two", "Three"])
        XCTAssertEqual(chat.ordered.map(\.answer), ["B", "C"])
        XCTAssertEqual(chat.context(for: chat.ordered[1]).map(\.content), ["Two", "B", "Three"])
        let context = try XCTUnwrap(chat.modelContext)
        let chats = try context.fetch(FetchDescriptor<Conversation>())
        XCTAssertEqual(chats.count, 2)
        reopened.select(chats.first { $0.title == "One" })
        XCTAssertEqual(reopened.selected?.ordered.first?.answer, "AБ")
        XCTAssertEqual(reopened.selected?.ordered.first?.status, "stopped")
    }

    func testFailureAndRetry() async throws {
        let service = Controlled()
        var streams = service.channel.stream.makeAsyncIterator()
        let model = try make(service)
        model.draft = "test"
        model.send()
        for reason in [ChatError.offline, .limit, .interrupted] {
            let stream = await streams.next()
            stream?.yield("partial")
            stream?.finish(throwing: reason)
            try await wait { model.active == nil }
            XCTAssertEqual(model.selected?.ordered.last?.error, reason)
            XCTAssertEqual(model.selected?.ordered.last?.answer, "partial")
            model.retry()
            XCTAssertEqual(model.active?.answer, "")
        }
        let final = await streams.next()
        final?.yield("done")
        final?.finish()
        try await wait { model.active == nil }
        XCTAssertEqual(model.selected?.ordered.map(\.answer), ["done"])
    }

    func testPendingRestoredAsInterrupted() throws {
        let container = try ModelContainer(for: Conversation.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let history = History(container)
        let (_, turn) = history.append("Question", to: nil)
        turn.answer = "part"
        try history.context.save()
        let restored = try history.restore()
        XCTAssertEqual(restored?.ordered.first?.error, .interrupted)
        XCTAssertEqual(restored?.ordered.first?.answer, "part")
    }
}

final class ProtocolTests: XCTestCase {
    func testAnswerPresentation() {
        let source = "1. **Небо**\n2. Свет\n\nИтог"
        let finished = AnswerText.display(source, streaming: false)
        XCTAssertEqual(String(finished.characters), "1. Небо\n2. Свет\n\nИтог")
        XCTAssertTrue(finished.runs.contains { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true })
        XCTAssertEqual(String(AnswerText.display(source, streaming: true).characters), source)
        for text in ["```swift\nlet a = 2 * 3\n```", "[сайт](https://example.org)"] {
            XCTAssertEqual(String(AnswerText.display(text, streaming: false).characters), text)
        }
    }

    func testEvents() throws {
        XCTAssertEqual(try Event.parse(": keepalive"), .skip)
        XCTAssertEqual(try Event.parse(#"data: {"choices":[{"delta":{"role":"assistant"}}]}"#), .skip)
        XCTAssertEqual(try Event.parse(#"data: {"choices":[{"delta":{"content":" Привет"}}]}"#), .chunk(" Привет"))
        XCTAssertEqual(try Event.parse("data:[DONE]"), .done)
        XCTAssertThrowsError(try Event.parse("data: {"))
        XCTAssertThrowsError(try Event.parse(#"data: {"choices":[{"finish_reason":"length"}]}"#))
    }

    func testRequestAndErrors() throws {
        XCTAssertThrowsError(try GroqClient(key: nil).request([]))
        let request = try GroqClient(key: "fixture").request([Message(role: "user", content: "hello")])
        let body = try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any]
        XCTAssertEqual(body?["stream"] as? Bool, true)
        XCTAssertEqual(body?["model"] as? String, GroqClient.model)
        XCTAssertEqual(ChatError.classify(URLError(.notConnectedToInternet)), .offline)
        for (code, error) in [(429, ChatError.limit), (401, .key), (503, .service), (413, .tooLong)] {
            XCTAssertThrowsError(try ChatError.check(code)) { XCTAssertEqual($0 as? ChatError, error) }
        }
    }
}
