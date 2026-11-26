import FloatCore
import Foundation
import Testing

@Test func draftLinkPreservesThreadPathAndEncodesPrompt() throws {
    let thread = ThreadReference(threadId: "thread/1", link: nil, environmentID: "remote")
    let draft = "C++ & Swift #1\nTry this? 🐈"
    let url = try #require(thread.desktopURL(prefilling: draft))
    let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
    #expect(parts.percentEncodedPath == "/remote/thread%2F1")
    #expect(parts.queryItems == [URLQueryItem(name: "prompt", value: draft)])
    #expect(parts.percentEncodedQuery?.contains("C%2B%2B") == true)
    #expect(thread.desktopURL(prefilling: " \n ") == thread.desktopURL)
}

@Test func draftLinkHonorsT3sUTF16Limit() {
    let thread = ThreadReference(threadId: "thread", link: nil, environmentID: "remote")
    let prompt = String(repeating: "🐈", count: 4_000)
    #expect(thread.desktopURL(prefilling: prompt) != nil)
    #expect(thread.desktopURL(prefilling: prompt + "!") == nil)
}
