import Testing
@testable import Ebb

@Suite struct AccountDetailTests {
    @Test func accountsAreSortedByNameAcrossProviders() {
        let accounts = [
            AccountDetail(email: "Zoë@example.com", plan: nil, status: .stale),
            AccountDetail(email: "Build 10", plan: nil, status: .health(.ok), provider: "gemini"),
            AccountDetail(email: "build 2", plan: nil, status: .active, provider: "codex"),
        ]

        #expect(AccountDetail.orderedForDisplay(accounts).map(\.provider) == ["codex", "gemini", "claude"])
    }

    @Test func loginsWithTheSameEmailKeepDistinctRowIdentities() {
        let accounts = [
            AccountDetail(email: "a@example.com", plan: nil, status: .active, fileName: "claude-a.json"),
            AccountDetail(email: "a@example.com", plan: nil, status: .active, fileName: "claude-b.json"),
            AccountDetail(email: "a@example.com", plan: nil, status: .active, provider: "codex", fileName: "codex-a.json"),
        ]

        #expect(Set(accounts.map(\.id)).count == accounts.count)
        #expect(AccountDetail.orderedForDisplay(Array(accounts.reversed())).map(\.id) == accounts.map(\.id))
    }
}
