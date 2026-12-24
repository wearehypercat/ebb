import Foundation

/// A grant is scoped to its login. Keep its identifier in memory only.
public struct ManualReset: Equatable, Sendable {
    public let id: String?
    public let kind: String
    public let count: Int
    public let available: Bool
    public let expiry: Date?
    /// The windows it refills, as the usage API names them. Empty when the answer didn't say.
    public let clears: Set<String>

    public static let session = "five_hour"
    public static let week = "seven_day"
    /// The Fable weekly cap's name in `clears`.
    public static let fable = "seven_day_overage_included"

    public init(id: String?, kind: String, count: Int, available: Bool, expiry: Date?, clears: Set<String> = []) {
        self.id = id
        self.kind = kind
        self.count = count
        self.available = available
        self.expiry = expiry
        self.clears = clears
    }

    public func isCurrent(at now: Date) -> Bool { expiry.map { $0 > now } ?? true }
    public func expiresSoon(at now: Date) -> Bool {
        isCurrent(at: now) && (expiry?.timeIntervalSince(now) ?? .infinity) <= 86400
    }

    public static func parse(_ data: Data) -> [ManualReset]? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let status = root["cedar_ember"] as? [String: Any],
              status["ineligible_reason"] as? String != "surface",
              let eligible = status["eligible"] as? Bool,
              let grants = status["grants"] as? [[String: Any]] else { return nil }
        var result = [ManualReset]()
        for grant in grants {
            guard let count = grant["resets_left"] as? Int, count >= 0 else { return nil }
            guard count > 0 else { continue }
            let kind = grant["gives_back_weekly"] as? Bool == true ? "Fable" :
                (["full": "Full", "weekly": "Weekly", "session": "5-hour"][grant["type"] as? String ?? ""] ?? "Manual")
            let expiry = (grant["ends_at"] as? String).flatMap(UsageLimit.parseTimestamp)
            if let end = grant["ends_at"], !(end is NSNull), expiry == nil { return nil }
            let ready = eligible && grant["usable_now"] as? Bool == true && grant["paused"] as? Bool != true
                && (grant["use_requires_limit"] as? Bool != true || status["at_limit"] as? Bool == true)
            result.append(ManualReset(id: grant["id"] as? String, kind: kind, count: count, available: ready, expiry: expiry,
                                      clears: Set(grant["clears"] as? [String] ?? [])))
        }
        return result.sorted { ($0.expiry ?? .distantFuture) < ($1.expiry ?? .distantFuture) }
    }
}
