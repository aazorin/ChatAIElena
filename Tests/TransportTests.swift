import Foundation
import XCTest
@testable import ChatAIElena

private class Fixture: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let scenario = request.value(forHTTPHeaderField: "Test-Scenario")
        if scenario == "offline" {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: scenario == "limit" ? 429 : 200,
                                       httpVersion: nil, headerFields: ["Content-Type": "text/event-stream"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        let events = ["data: {\"choices\":[{\"delta\":{\"content\":\"А\"}}]}\r\n\r\n",
                      "data: {\"choices\":[{\"delta\":{\"content\":\" Б\"}}]}\n\n",
                      scenario == "cut" ? "" : "data: [DONE]\n\n"]
        for byte in events.joined().utf8 {
            client?.urlProtocol(self, didLoad: Data([byte]))
        }
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor
final class TransportTests: XCTestCase {
    func testFragmentedSSEAndFailures() async {
        for (scenario, expected) in [("success", nil), ("offline", ChatError.offline),
                                     ("limit", .limit), ("cut", .interrupted)] {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [Fixture.self]
            configuration.httpAdditionalHeaders = ["Test-Scenario": scenario]
            let session = URLSession(configuration: configuration)
            defer { session.invalidateAndCancel() }
            let service = GroqClient(session: session, key: "fixture")
            var chunks = [String]()
            var failure: ChatError?
            do {
                for try await piece in service.stream([]) { chunks.append(piece) }
            } catch {
                failure = error as? ChatError
            }
            XCTAssertEqual(failure, expected, scenario)
            XCTAssertEqual(chunks, (scenario == "success" || scenario == "cut") ? ["А", " Б"] : [], scenario)
        }
    }
}
