import Foundation
import Testing
@testable import DialKit

struct DialPreferencesTests {
    @Test func newSettingsAndPersistence() throws {
        let suite = "FormaDialTests." + UUID().uuidString
        let store = try #require(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        let start = DialPreferences(defaults: store)
        #expect(start.delay == 0.3)
        #expect(start.seconds == "0,3")
        #expect(start.transparency == 30)
        let personal = DialPreferences(delay: 0.458, transparency: 42)
        personal.save(in: store)
        #expect(DialPreferences(defaults: store) == personal)
        #expect(personal.seconds == "0,46")
        start.save(in: store)
        #expect(DialPreferences(defaults: store) == start)
    }

    @Test func acceptedValues() {
        #expect(DialPreferences.parseDelay(" 0,27 ") == 0.27)
        #expect(DialPreferences.parseDelay("1.45") == 1.45)
        for text in ["0,09", "NaN", "3,01", "-1", ""] {
            #expect(DialPreferences.parseDelay(text) == nil)
        }
        #expect(DialPreferences(delay: .nan).delay == 0.3)
        #expect(DialPreferences(transparency: 100).transparency == 55)
    }
}
