import Foundation

struct Message: Codable, Equatable, Sendable {
    let role: String
    let content: String
}

protocol ChatService: Sendable {
    func stream(_ messages: [Message]) -> AsyncThrowingStream<String, Error>
}

enum ChatError: String, Error {
    case key, offline, limit, interrupted, service, tooLong

    var description: String {
        switch self {
        case .key: "Проверьте тестовый ключ Groq в сборке."
        case .offline: "Нет соединения. Проверьте интернет."
        case .limit: "Лимит Groq исчерпан. Повторите позже."
        case .interrupted: "Ответ прервался. Попробуйте ещё раз."
        case .service: "Сервис недоступен. Попробуйте позже."
        case .tooLong: "Запрос слишком длинный. Сократите текст."
        }
    }

    static func check(_ status: Int) throws {
        switch status {
        case 200: return
        case 401, 403: throw Self.key
        case 413: throw Self.tooLong
        case 429: throw Self.limit
        default: throw Self.service
        }
    }

    static func classify(_ error: Error) -> Self {
        if let known = error as? Self { return known }
        if let url = error as? URLError {
            switch url.code {
            case .notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                return .offline
            default: break
            }
        }
        return .interrupted
    }
}

struct GroqClient: ChatService {
    static let model = "openai/gpt-oss-20b"
    let session: URLSession
    let key: String?

    init(session: URLSession = .shared, key: String? = Self.bundledKey()) {
        self.session = session
        self.key = key
    }

    private static func bundledKey() -> String? {
        guard let url = Bundle.main.url(forResource: "Access", withExtension: "bin"),
              let bytes = try? Data(contentsOf: url),
              !bytes.isEmpty, bytes.count.isMultiple(of: 2) else { return nil }
        let half = bytes.count / 2
        return String(bytes: zip(bytes.prefix(half), bytes.suffix(half)).map(^), encoding: .utf8)
    }

    func request(_ messages: [Message]) throws -> URLRequest {
        guard let key, !key.isEmpty else { throw ChatError.key }
        struct Body: Encodable {
            let messages: [Message]
            let model = GroqClient.model
            let stream = true
            let reasoning_effort = "low"
            let max_completion_tokens = 2048
        }
        var request = URLRequest(url: URL(string: "https://api.groq.com/openai/v1/chat/completions")!)
        request.timeoutInterval = 45
        request.httpMethod = "POST"
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(Body(messages: messages))
        return request
    }

    func stream(_ messages: [Message]) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let worker = Task {
                do {
                    try Task.checkCancellation()
                    let (bytes, response) = try await session.bytes(for: request(messages))
                    defer { bytes.task.cancel() }
                    guard let http = response as? HTTPURLResponse else { throw ChatError.service }
                    try ChatError.check(http.statusCode)
                    for try await line in bytes.lines {
                        try Task.checkCancellation()
                        switch try Event.parse(line) {
                        case .skip: continue
                        case .chunk(let text): continuation.yield(text)
                        case .done:
                            continuation.finish()
                            return
                        }
                    }
                    throw ChatError.interrupted
                } catch {
                    continuation.finish(throwing: ChatError.classify(error))
                }
            }
            continuation.onTermination = { _ in worker.cancel() }
        }
    }
}

enum Event: Equatable {
    case skip, chunk(String), done

    private struct Payload: Decodable {
        struct Choice: Decodable {
            struct Delta: Decodable { let content: String? }
            let delta: Delta?
            let finish_reason: String?
        }
        let choices: [Choice]
    }

    static func parse(_ line: String) throws -> Self {
        guard line.hasPrefix("data:") else { return .skip }
        let data = line.dropFirst(5).trimmingCharacters(in: .whitespacesAndNewlines)
        if data == "[DONE]" { return .done }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: Data(data.utf8))
        else { throw ChatError.interrupted }
        guard let choice = payload.choices.first else { return .skip }
        if let reason = choice.finish_reason, reason != "stop" { throw ChatError.interrupted }
        guard let content = choice.delta?.content, !content.isEmpty else { return .skip }
        return .chunk(content)
    }
}
