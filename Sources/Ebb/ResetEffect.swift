import EbbCore
import Foundation

/// What a manual reset does to one of the account's windows.
struct ResetEffect: Equatable {
    let title: String
    /// Percent left now; `nil` without a reading.
    let percent: Int?
    let isRestored: Bool
}

extension AccountDetail {
    func fableFree(at now: Date) -> Double? {
        guard let fableWeekly, fableWeekly.resetsAt.map({ $0 > now }) ?? true else { return nil }
        return 100 - fableWeekly.used(at: now)
    }

    /// `nil` until a recent reading says which resets the account holds; empty when it holds none.
    func currentResets(at now: Date) -> [ManualReset]? {
        guard let manualReading, now.timeIntervalSince(manualReading.date) < ReadingChoice.usageLifetime else { return nil }
        return manualReading.manualResets?.filter { $0.isCurrent(at: now) }
    }

    /// Each window the account has, and whether the grant refills it.
    func effects(of grant: ManualReset, at now: Date) -> [ResetEffect] {
        func effect(_ title: String, _ free: Double?, _ window: String) -> ResetEffect {
            ResetEffect(title: title, percent: free.map { PoolLevel($0).percent }, isRestored: grant.clears.contains(window))
        }
        var effects = [effect(ProviderDisplay.shortWindow(provider).abbreviation, sessionFree, ManualReset.session)]
        if !hasNoWeeklyCap { effects.append(effect(String(localized: "Week"), weeklyFree, ManualReset.week)) }
        if showsFableWeekly { effects.append(effect("Fable", fableFree(at: now), ManualReset.fable)) }
        return effects
    }

    /// A window that's nearly spent, and a reset ready to refill it.
    func isWorthResetting(_ grants: [ManualReset], at now: Date) -> Bool {
        grants.contains { grant in
            grant.available && effects(of: grant, at: now).contains { $0.isRestored && ($0.percent ?? 100) < 20 }
        }
    }
}
