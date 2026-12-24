import EbbCore
import Foundation
import Testing
@testable import Ebb

@Suite struct ResetEffectTests {
    private let now = Date(timeIntervalSince1970: 1_798_135_200) // 2026-12-24 18:00 UTC
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    private func grant(_ kind: String, _ clears: Set<String>, available: Bool = true, expiresIn: TimeInterval? = nil) -> ManualReset {
        ManualReset(id: kind, kind: kind, count: 1, available: available, expiry: expiresIn.map { now + $0 }, clears: clears)
    }

    private func account(week: Double, fable: Double) -> AccountDetail {
        AccountDetail(
            email: "a@example.com", plan: nil, status: .active, sessionFree: 78, weeklyFree: week, readAt: now,
            fableWeekly: UsageLimit(kind: .weeklyScoped, usedPercent: 100 - fable, resetsAt: now + 3600, scopedModel: "Fable")
        )
    }

    @Test func aFableResetLeavesTheWeekAlone() {
        let effects = account(week: 9, fable: 0).effects(of: grant("Fable", [ManualReset.session, ManualReset.fable]), at: now)
        #expect(effects.map(\.percent) == [78, 9, 0])
        #expect(effects.map(\.isRestored) == [true, false, true])
    }

    @Test func onlyANearlySpentWindowTheGrantRefillsIsWorthAReset() {
        let full = grant("Full", [ManualReset.session, ManualReset.week, ManualReset.fable])
        let fable = grant("Fable", [ManualReset.session, ManualReset.fable])
        #expect(account(week: 9, fable: 60).isWorthResetting([full], at: now))
        #expect(!account(week: 9, fable: 60).isWorthResetting([fable], at: now))
        #expect(!account(week: 49, fable: 34).isWorthResetting([full], at: now))
        #expect(!account(week: 0, fable: 0).isWorthResetting([grant("Full", full.clears, available: false)], at: now))
    }

    @Test func resetsAreUnknownWithoutARecentReadingAndGoneOnceExpired() {
        var detail = account(week: 9, fable: 0)
        #expect(detail.currentResets(at: now) == nil)
        var reading = DatedLimits(limits: [], date: now)
        #expect(reading.manualResets == nil)
        reading.manualResets = [grant("Full", [], expiresIn: 60)]
        detail.manualReading = reading
        #expect(detail.currentResets(at: now)?.count == 1)
        #expect(detail.currentResets(at: now + 61) == [])
        #expect(detail.currentResets(at: now + ReadingChoice.usageLifetime) == nil)
    }

    @Test func theNoticeCountsOnlyUsableResetsAboutToExpire() throws {
        let soon = grant("Full", [], expiresIn: 13 * 3600)
        let later = grant("Fable", [], expiresIn: 74 * 86400)
        let held = grant("Full", [], available: false, expiresIn: 3600)
        #expect(try #require(ResetText.expiring([soon, soon, later, held], now: now)).hasPrefix("2 full resets expire "))
        #expect(try #require(ResetText.expiring([soon], now: now)).hasPrefix("1 full reset expires "))
        #expect(ResetText.expiring([later, held], now: now) == nil)
    }

    @Test func deadlinesReadAsTonightTodayAndTomorrow() {
        // 10 AM in Los Angeles.
        #expect(ResetText.deadline(now + 13 * 3600 + 59 * 60, now: now, calendar: calendar).hasPrefix("tonight at "))
        #expect(ResetText.deadline(now + 3600, now: now, calendar: calendar).hasPrefix("today at "))
        #expect(ResetText.deadline(now + 15 * 3600, now: now, calendar: calendar).hasPrefix("tomorrow at "))
        #expect(ResetText.deadline(now + 74 * 86400, now: now, calendar: calendar).hasPrefix("on "))
    }

    @Test func accountsGroupInTheSummarysOrderWithTheRestAfter() {
        let accounts = ["xai", "codex", "claude", "gemini", "claude"].map {
            AccountDetail(email: "a@example.com", plan: nil, status: .active, provider: $0)
        }
        let groups = AccountGroup.make(accounts, order: ["claude", "devin", "codex"])
        #expect(groups.map(\.provider) == ["claude", "codex", "gemini", "xai"])
        #expect(groups.map(\.offset) == [0, 2, 3, 4])
    }
}
