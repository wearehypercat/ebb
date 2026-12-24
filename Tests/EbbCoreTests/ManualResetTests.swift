import Foundation
import Testing
@testable import EbbCore

@Test func manualResetGrants() throws {
    let payload = Data(#"""
    {"limits":[],"cedar_ember":{"eligible":true,"grants":[
    {"type":"full","resets_left":1,"usable_now":true,"gives_back_weekly":true,"paused":true},
    {"type":"full","resets_left":0},
    {"type":"full","resets_left":1,"usable_now":true,"clears":["five_hour","seven_day"],"ends_at":"2026-12-25T07:59:00+00:00"}]}}
    """#.utf8)
    let grants = try #require(ClaudeProvider().readUsageCall(payload)?.manualResets)
    #expect(grants.map(\.kind) == ["Full", "Fable"])
    #expect(grants.map(\.available) == [true, false])
    #expect(grants.map(\.clears) == [[ManualReset.session, ManualReset.week], []])
    let expiry = try #require(grants[0].expiry)
    #expect(grants[0].expiresSoon(at: expiry.addingTimeInterval(-86400)))
    #expect(!grants[0].expiresSoon(at: expiry.addingTimeInterval(-86401)))
    #expect(!grants[0].isCurrent(at: expiry))
    #expect(ManualReset.parse(Data(#"{"cedar_ember":{"eligible":false,"ineligible_reason":"surface","grants":[]}}"#.utf8)) == nil)
    #expect(ManualReset.parse(Data(#"{"cedar_ember":{"eligible":true,"grants":[]}}"#.utf8)) == [])
    #expect(ManualReset.parse(Data("{}".utf8)) == nil)
}
