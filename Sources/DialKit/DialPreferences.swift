import Foundation

public struct DialPreferences: Equatable, Sendable {
    public static let delayRange = 0.1...3.0
    public static let defaultDelay = 0.3
    public static let defaultTransparency = 30
    public static let transparencyRange = 10...55
    public let delay: Double
    public let transparency: Int

    public init(delay: Double = defaultDelay, transparency: Int = defaultTransparency) {
        let valid = delay.isFinite ? delay : Self.defaultDelay
        self.delay = (min(max(valid, Self.delayRange.lowerBound), Self.delayRange.upperBound) * 100).rounded() / 100
        self.transparency = min(max(transparency, Self.transparencyRange.lowerBound), Self.transparencyRange.upperBound)
    }

    public init(defaults: UserDefaults) {
        self.init(delay: defaults.object(forKey: "holdSeconds") as? Double ?? Self.defaultDelay,
                  transparency: defaults.object(forKey: "wheelTransparency") as? Int ?? Self.defaultTransparency)
    }

    public func save(in defaults: UserDefaults) {
        defaults.set(delay, forKey: "holdSeconds")
        defaults.set(transparency, forKey: "wheelTransparency")
    }

    public static func parseDelay(_ input: String) -> Double? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard let seconds = Double(text), delayRange.contains(seconds) else { return nil }
        return DialPreferences(delay: seconds).delay
    }

    public var seconds: String {
        var value = String(format: "%.2f", delay).replacingOccurrences(of: ".", with: ",")
        if value.hasSuffix("0") { value.removeLast() }
        return value
    }
}
