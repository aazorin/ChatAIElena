import Foundation

@main
struct CheckGroq {
    static func main() async {
        do {
            let bytes = try Data(contentsOf: URL(fileURLWithPath: "App/Access.bin"))
            let half = bytes.count / 2
            let key = String(decoding: zip(bytes.prefix(half), bytes.suffix(half)).map(^), as: UTF8.self)
            guard bytes.count.isMultiple(of: 2), key.hasPrefix("gsk_") else { throw ChatError.key }
            let client = GroqClient(session: .shared, key: key)
            var request = try client.request([Message(role: "user", content: "Reply with just OK")])
            var body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
            body["max_completion_tokens"] = 256
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (stream, response) = try await URLSession.shared.bytes(for: request)
            guard let http = response as? HTTPURLResponse else { throw ChatError.service }
            print("HTTP \(http.statusCode)")
            try ChatError.check(http.statusCode)
            var chunks = 0
            var done = false
            for try await line in stream.lines {
                switch try Event.parse(line) {
                case .chunk: chunks += 1
                case .done: done = true
                case .skip: continue
                }
                if done { break }
            }
            guard done, chunks > 0 else { throw ChatError.interrupted }
            print("SSE [DONE], фрагментов текста — \(chunks)")
            for unit in ["requests", "tokens"] {
                guard let header = http.value(forHTTPHeaderField: "x-ratelimit-remaining-" + unit),
                      let count = Int(header), count > 0 else {
                    print("Нет подтверждения остатка \(unit)")
                    exit(2)
                }
                print("remaining-\(unit) = \(count)")
            }
        } catch {
            print("Проверка не пройдена. \(ChatError.classify(error).description)")
            exit(1)
        }
    }
}
