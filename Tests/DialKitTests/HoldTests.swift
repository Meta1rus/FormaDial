import Foundation
import Testing
@testable import DialKit

struct HoldTests {
    @Test func onlyAnUninterruptedHoldCanOwnADrag() {
        var hold = Hold()
        let click = hold.begin(at: .zero)
        hold.reset()
        let ignoredClick = !hold.activate(click)
        #expect(ignoredClick)
        let drag = hold.begin(at: .zero)
        let passedEarlyDrag = !hold.drag(to: CGPoint(x: 12, y: 1))
        #expect(passedEarlyDrag)
        let ignoredDrag = !hold.activate(drag)
        #expect(ignoredDrag)
        let first = hold.begin(at: .zero)
        let latest = hold.begin(at: .zero)
        let expired = !hold.activate(first)
        #expect(expired)
        let allowedJitter = !hold.drag(to: CGPoint(x: 2, y: 1))
        #expect(allowedJitter)
        let opened = hold.activate(latest)
        #expect(opened)
        #expect(!hold.travelled)
        let consumedMovement = hold.drag(to: CGPoint(x: 90, y: 14))
        #expect(consumedMovement)
        #expect(hold.travelled)
        hold.reset()
        let passedAfterReset = !hold.drag(to: .zero)
        #expect(passedAfterReset)
    }

    @Test func sectorsAndScreenEdges() {
        for count in 2...12 {
            for i in 0..<count {
                let theta = Double(i) * 2 * .pi / Double(count)
                let point = CGPoint(x: 167 + 120 * sin(theta), y: 167 - 120 * cos(theta))
                #expect(Radial.sector(at: point, count: count) == i)
            }
        }
        #expect(Radial.sector(at: CGPoint(x: 167, y: 167), count: 8) == nil)
        #expect(Radial.sector(at: .zero, count: 8) == nil)
        let secondary = CGRect(x: -1440, y: 45, width: 1440, height: 900)
        for corner in [CGPoint(x: -1440, y: 45), CGPoint(x: -1, y: 940), CGPoint(x: -1410, y: 870)] {
            let frame = Radial.frame(around: corner, visible: secondary)
            #expect(secondary.contains(frame))
            #expect(frame.contains(corner))
        }
    }
}

struct DeferredPressTests {
    @Test func thumbnailClickOnlyPassesThroughOnce() {
        var media = DeferredPress<Int>()
        media.begin(14)
        #expect(media.pending)
        let forwarded = media.take()
        let second = media.take()
        #expect(forwarded == 14)
        #expect(second == nil)
        #expect(!media.claimed)
    }

    @Test func holdSwallowsBothEndsAndResets() {
        var press = DeferredPress<Int>()
        press.begin(17)
        press.claim()
        let event = press.take()
        #expect(event == nil)
        #expect(press.claimed)
        press.begin(nil)
        #expect(!press.pending)
        press.claim()
        #expect(!press.claimed)
    }
}
