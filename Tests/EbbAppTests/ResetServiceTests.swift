import EbbCore
import Foundation
import Testing
@testable import Ebb

private func ok(_ body: String) -> ResetService.Answer { .init(status: 200, body: Data(body.utf8)) }

@MainActor @Test func confirmOnlyMatchingReset() async throws {
    let login = Data(#"{"files":[{"name":"example","provider":"claude","email":"a@example.com","auth_index":"one"}]}"#.utf8)
    let file = try #require(ProxyAuthFile.parseList(login)?.first)
    let usage = Data(#"{"limits":[],"cedar_ember":{"eligible":true,"grants":[{"id":"full-test","type":"full","resets_left":1,"usable_now":true}]}}"#.utf8)
    let grant = try #require(ManualReset.parse(usage)?.first)
    var sent = [ProxyAPICall]()
    var email = "wrong@example.com"
    var response: ResetService.Answer?
    let service = ResetService { call in
        if call.method == "POST" { sent.append(call); return response }
        if call.url.path.hasSuffix("profile") {
            return ok(#"{"account":{"email":"\#(email)"},"organization":{"uuid":"00000000-1111-2222-3333-444444444444"}}"#)
        }
        return .init(status: 200, body: usage)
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
    for status in [401, 403] {
        response = .init(status: status, body: Data(#"{"error":{"type":"permission_error"}}"#.utf8))
        let refused = await service.redeem(grant, file: file)
        #expect(refused == .refused)
    }
    // A server error may have come after the reset was spent.
    response = .init(status: 502, body: Data())
    let broken = await service.redeem(grant, file: file)
    #expect(broken == .uncertain)
    #expect(sent.count == 4)
    response = ok(#"{"result":"reset"}"#)
    let used = await service.redeem(grant, file: file)
    #expect(used == .used)
}

/// The proxy answers 200 and carries Anthropic's status inside; its own failure says nothing about the reset.
@MainActor @Test func anAnswerKeepsAnthropicsStatus() {
    let wrapped = Data(#"{"status_code":403,"body":"{}"}"#.utf8)
    #expect(ResetService.unwrap((200, wrapped))?.status == 403)
    #expect(ResetService.unwrap((200, wrapped))?.success == nil)
    #expect(ResetService.unwrap((403, wrapped)) == nil)
}
