import Foundation
import Testing
@testable import DODO

@MainActor
@Test func systemBadgesFollowLocaleAndShowYearsOutsideCurrentYear() throws {
    let date = try TaskRecord.dayFormat.parseStrategy.parse("2026-11-04")
    let otherYear = try TaskRecord.dayFormat.parseStrategy.parse("2027-11-04")
    for identifier in ["en_US", "en_GB", "ja_JP", "de_DE", "zh_TW"] {
        let locale = Locale(identifier: identifier)
        let expected = DateFormatter()
        expected.locale = locale
        expected.dateStyle = .short
        let format = SystemBadgeFormat(locale: locale)
        #expect(format.string(from: date, showsCurrentYear: true, now: date) == expected.string(from: date))
        #expect(format.string(from: date, showsCurrentYear: false, now: otherYear) == expected.string(from: date))
        #expect(format.string(from: date, showsCurrentYear: false, now: date) != expected.string(from: date))
    }
    let us = SystemBadgeFormat(locale: Locale(identifier: "en_US"))
    let uk = SystemBadgeFormat(locale: Locale(identifier: "en_GB"))
    #expect(us.string(from: date, showsCurrentYear: false, now: date) == "11/4")
    #expect(uk.string(from: date, showsCurrentYear: false, now: date) == "04/11")
}

@MainActor
@Test func dateBadgesDefaultToSystemUnlessExplicitlyCustomized() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(true, forKey: "dateBadgeAbbreviatesMonth")
    var preferences = BackupPreferences(defaults: defaults)
    #expect(preferences.dateBadgeUsesSystem == true)
    #expect(defaults.object(forKey: "dateBadgeUsesSystem") == nil)

    preferences.dateBadgeUsesSystem = false
    preferences.apply(to: defaults)
    #expect(BackupPreferences(defaults: defaults).dateBadgeUsesSystem == false)

    preferences.dateBadgeUsesSystem = nil
    let legacy = try JSONDecoder().decode(BackupPreferences.self, from: JSONEncoder().encode(preferences))
    legacy.apply(to: defaults)
    #expect(defaults.bool(forKey: "dateBadgeUsesSystem"))
    #expect(defaults.bool(forKey: "dateBadgeAbbreviatesMonth"))
}
