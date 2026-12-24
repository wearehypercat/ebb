import EbbCore
import Foundation
import Testing
@testable import Ebb

@MainActor @Test func confirmOnlyMatchingReset() async throws {
    let login = Data(#"{"files":[{"name":"example","provider":"claude","email":"a@example.com","auth_index":"one"}]}"#.utf8)
    let file = try #require(ProxyAuthFile.parseList(login)?.first)
    let usage = Data(#"{"limits":[],"cedar_ember":{"eligible":true,"grants":[{"id":"full-test","type":"full","resets_left":1,"usable_now":true}]}}"#.utf8)
    let grant = try #require(ManualReset.parse(usage)?.first)
    var sent = [ProxyAPICall]()
    var email = "wrong@example.com"
    var response: Data?
    let service = ResetService { call in
        if call.method == "POST" { sent.append(call); return response }
        if call.url.path.hasSuffix("profile") {
            return Data(#"{"account":{"email":"\#(email)"},"organization":{"uuid":"00000000-1111-2222-3333-444444444444"}}"#.utf8)
        }
        return usage
    }
    let mismatch = await service.redeem(grant, file: file)
    #expect(mismatch == .failed && sent.isEmpty)
    email = "a@example.com"
    let uncertain = await service.redeem(grant, file: file)
    #expect(uncertain == .uncertain && sent.count == 1)
    let post = try #require(sent.first)
    #expect(post.authIndex == "one")
    #expect(post.url.absoluteString == "https://api.anthropic.com/api/organizations/00000000-1111-2222-3333-444444444444/reset_rate_limits")
    let body = try JSONDecoder().decode([String:String].self, from: Data((post.data ?? "").utf8))
    #expect(body["grant_id"] == "full-test" && body["program"] == "cedar_ember")
    #expect(UUID(uuidString: body["request_id"] ?? "") != nil)
    response = Data(#"{"result":"reset"}"#.utf8)
    let used = await service.redeem(grant, file: file)
    #expect(used == .used)
}
