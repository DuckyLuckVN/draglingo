import Foundation
import Testing
@testable import DragLingoCore

@Test func comparesVersionsByNumber() throws {
    func v(_ text: String) throws -> Version { try #require(Version(text)) }
    #expect(try v("0.9.0") < v("0.13.0"))
    #expect(try v("v1.0") > v("0.99.9"))
    #expect(try v("1.0") == v("v1.0.0"))
    for bad in ["", "v", "1..2", "1.2-beta", "1.2.3.4.5", "-1.0", "latest", "99999999999999999999"] { #expect(Version(bad) == nil, "\(bad)") }
}

@Test func asksGitHubWithoutPersonalDetails() async throws {
    func answer(_ status: Int, _ body: String) -> Send {
        { request in
            #expect(request.url?.host() == "api.github.com" && request.url?.query() == nil && request.httpBody == nil)
            #expect(request.allHTTPHeaderFields == ["User-Agent": "DragLingo"])
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }
    #expect(try await Version.latest(send: answer(200, #"{"tag_name":"v0.14.0","other":1}"#)).description == "0.14.0")
    for (status, body) in [(200, "junk"), (200, #"{"tag_name":"nightly"}"#), (403, #"{"tag_name":"v9.0"}"#), (404, "")] {
        await #expect(throws: Version.Unavailable.self) { try await Version.latest(send: answer(status, body)) }
    }
    await #expect(throws: Version.Unavailable.self) { try await Version.latest { _ in throw URLError(.notConnectedToInternet) } }
}
