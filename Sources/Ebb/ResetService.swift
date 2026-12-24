import Foundation
import EbbCore

/// A confirmation authorizes one grant on one account only. Never retry a POST.
@MainActor struct ResetService {
    /// What Anthropic answered, whatever the status. `nil` when the proxy didn't get or pass on an answer.
    struct Answer {
        let status: Int
        let body: Data
        var success: Data? { (200..<300).contains(status) ? body : nil }
    }

    typealias Send = (ProxyAPICall) async -> Answer?
    let send: Send

    static func unwrap(_ response: (status: Int, body: Data)?) -> Answer? {
        guard let response, response.status == 200,
              let wrapper = try? JSONSerialization.jsonObject(with: response.body) as? [String: Any],
              let status = wrapper["status_code"] as? Int,
              let body = wrapper["body"] as? String else { return nil }
        return Answer(status: status, body: Data(body.utf8))
    }

    func usage(_ file: ProxyAuthFile) async -> UsageCallReading? {
        guard let call = ClaudeProvider().usageCall(for: file), let body = await send(call)?.success else { return nil }
        return ClaudeProvider().readUsageCall(body)
    }

    enum Result: Equatable {
        case used, changed, failed, refused, uncertain
        var message: String {
            switch self {
            case .used: "Reset applied"
            case .changed: "Reset no longer available"
            case .failed: "Couldn’t verify account or reset"
            case .refused: "Anthropic refused. Nothing was spent."
            case .uncertain: "Result unknown. Check Claude before retrying."
            }
        }
    }

    func redeem(_ grant: ManualReset, file: ProxyAuthFile) async -> Result {
        guard file.provider == "claude", !file.isDisabled, let email = file.email, !email.isEmpty,
              let id = grant.id, id.wholeMatch(of: /[a-z0-9_-]{1,40}/) != nil,
              grant.available, grant.isCurrent(at: .now),
              var call = ClaudeProvider().planCall(for: file),
              let profile = await send(call)?.success,
              let root = try? JSONSerialization.jsonObject(with: profile) as? [String: Any],
              let account = root["account"] as? [String: Any],
              (account["email"] as? String)?.lowercased() == email.lowercased(),
              let org = root["organization"] as? [String: Any],
              let uuid = org["uuid"] as? String, UUID(uuidString: uuid) != nil,
              let grants = await usage(file)?.manualResets else { return .failed }
        guard grants.filter({ $0.id == id }) == [grant], grant.isCurrent(at: .now) else { return .changed }
        call.method = "POST"
        call.url = URL(string: "https://api.anthropic.com/api/organizations/\(uuid)/reset_rate_limits")!
        call.header["Content-Type"] = "application/json"
        call.header["User-Agent"] = "claude-cli/2.1.354 (external, cli) Ebb"
        let payload = ["program": "cedar_ember", "grant_id": id, "request_id": UUID().uuidString.lowercased()]
        guard let data = try? JSONEncoder().encode(payload) else { return .failed }
        call.data = String(decoding: data, as: UTF8.self)
        let response = await send(call)
        // Turned away before the reset was looked at: some logins can only spend one on claude.ai.
        if let status = response?.status, status == 401 || status == 403 { return .refused }
        guard let body = response?.success,
              let answer = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return .uncertain }
        switch answer["result"] as? String {
        case "reset": return .used
        case "already_used", "not_limited", "cooldown", "ineligible", "unavailable": return .changed
        default: return .uncertain
        }
    }
}
