import Foundation

/// Tracks the current pointer gesture independently of the Finder event delivery policy.
public struct Hold: Sendable {
    public private(set) var origin: CGPoint?
    public private(set) var active = false
    public private(set) var travelled = false
    public private(set) var ticket = 0

    public init() {}

    @discardableResult
    public mutating func begin(at point: CGPoint) -> Int {
        reset()
        origin = point
        return ticket
    }

    public mutating func reset() {
        ticket &+= 1
        origin = nil
        active = false
        travelled = false
    }

    public func waiting(for id: Int) -> Bool { ticket == id && origin != nil && !active }

    public mutating func activate(_ id: Int) -> Bool {
        guard waiting(for: id) else { return false }
        active = true
        return true
    }

    /// Return true only while a visible picker owns the drag.
    public mutating func drag(to point: CGPoint) -> Bool {
        guard let origin else { return false }
        let distance = hypot(point.x - origin.x, point.y - origin.y)
        if !active {
            if distance > 4 { reset() }
            return false
        }
        if distance >= 9 { travelled = true }
        return true
    }
}

public enum Radial {
    public static let diameter: CGFloat = 334

    public static func frame(around anchor: CGPoint, visible: CGRect) -> CGRect {
        let d = min(diameter, visible.width, visible.height)
        let x = min(max(anchor.x - d / 2, visible.minX), visible.maxX - d)
        let y = min(max(anchor.y - d / 2, visible.minY), visible.maxY - d)
        return CGRect(x: x, y: y, width: d, height: d)
    }

    /// Local coordinates in points, with the origin at top left.
    public static func sector(at point: CGPoint, size: CGFloat = diameter, count: Int) -> Int? {
        let dx = point.x - size / 2
        let dy = point.y - size / 2
        let radius = hypot(dx, dy)
        guard count > 0, size > 0, radius >= size * 0.245, radius <= size * 0.50 else { return nil }
        return Wheel.index(turns: Wheel.angle(x: dx, y: dy), startingAt: 0, count: count)
    }
}

/// Keep at most one original down event until a thumbnail click is disambiguated.
/// A short click or early drag gets its original event first, exactly once.
/// A completed long press stays entirely inside the picker.
public struct DeferredPress<Event> {
    private var original: Event?
    public private(set) var claimed = false

    public init() {}
    public var pending: Bool { original != nil }

    public mutating func begin(_ event: Event?) {
        original = event
        claimed = false
    }

    public mutating func claim() {
        claimed = original != nil
        original = nil
    }

    public mutating func take() -> Event? {
        defer { original = nil }
        return original
    }
}
