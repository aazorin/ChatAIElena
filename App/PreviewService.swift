#if DEBUG
import Foundation

/// Only loaded with -UITestChat and an isolated, in-memory store.
actor PreviewService: ChatService {
    private var attempts: Set<String> = []

    private func firstAttempt(_ prompt: String) -> Bool {
        attempts.insert(prompt).inserted
    }

    nonisolated func stream(_ messages: [Message]) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { output in
            let task = Task {
                let prompt = messages.last?.content ?? ""
                let first = await self.firstAttempt(prompt)
                let error = first ? ChatError(rawValue: prompt) : nil
                if prompt.hasPrefix("Объясни") {
                    // Let UI tests stop each phase without racing the simulator.
                    if !first { output.yield("Проверим, как появляется текст.") }
                    try await Task.sleep(for: .seconds(60))
                }
                try await Task.sleep(for: .milliseconds(950))
                if let error, error != .interrupted {
                    output.finish(throwing: error)
                    return
                }
                let sample = "Проверим, как появляется текст. Каждая часть ответа дополняет предыдущую."
                let count = prompt == "long" ? 24 : 1
                for index in 1...count {
                    if count > 1 { output.yield("\(index). ") }
                    for word in sample.split(separator: " ") {
                        output.yield(String(word) + " ")
                        try await Task.sleep(for: .milliseconds(count > 1 ? 10 : 220))
                    }
                    output.yield("\n\n")
                }
                output.finish(throwing: error)
            }
            output.onTermination = { _ in task.cancel() }
        }
    }
}
#endif
