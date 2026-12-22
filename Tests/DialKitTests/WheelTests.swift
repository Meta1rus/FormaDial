import Testing
@testable import DialKit

struct WheelTests {
    @Test func pointingAndWraparound() {
        #expect(Wheel.offset(0, 7, count: 8) == -1)
        #expect(Wheel.offset(7, 0, count: 8) == 1)
        #expect(Wheel.index(turns: Wheel.angle(x: 0, y: -4), startingAt: 3, count: 4) == 3)
        #expect(Wheel.index(turns: Wheel.angle(x: 4, y: 0), startingAt: 3, count: 4) == 0)
        #expect(Wheel.index(turns: -2.25, startingAt: 0, count: 8) == 6)
        for count in 2...12 {
            for source in 0..<count {
                for destination in 0..<count {
                    let distance = Wheel.offset(source, destination, count: count)
                    #expect(abs(distance) <= count / 2)
                    #expect(Wheel.index(turns: Double(distance) / Double(count), startingAt: source, count: count) == destination)
                }
            }
        }
    }
}
