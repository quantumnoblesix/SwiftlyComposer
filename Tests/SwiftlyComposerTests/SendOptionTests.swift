#if canImport(UIKit)
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import SwiftlyComposer

@MainActor
@Suite struct SendOptionTests {
    // MARK: Options

    @Test func configurationOffersOptionsOnlyWhereTheyWork() {
        let options: [ComposerSendOption] = [.silent, .schedule, .custom(id: "x", title: "X") {}]
        func ids(isEditing: Bool = false, deliver: (@MainActor (ComposerDelivery) -> Void)?) -> [String] {
            ComposerSendButton.Configuration(isEnabled: true, isEditing: isEditing, send: {}, options: options, deliver: deliver).options.map(\.id)
        }
        #expect(ids { _ in } == ["silent", "schedule", "x"])
        #expect(ids(deliver: nil) == ["x"])
        #expect(ids(isEditing: true) { _ in } == [])
    }

    @Test func configurationWithoutOptionsStillCompilesAsBefore() {
        var sent = 0
        let configuration = ComposerSendButton.Configuration(isEnabled: true, isEditing: false) { sent += 1 }
        configuration.send()
        #expect(sent == 1)
        #expect(configuration.options.isEmpty)
        #expect(configuration.deliver == nil)
    }

    @Test func titlesAndImages() {
        var strings = ComposerSendOptionStrings()
        strings.sendSilently = "Invia senza suono"
        #expect(ComposerSendOption.silent.resolvedTitle(strings) == "Invia senza suono")
        #expect(ComposerSendOption.schedule.title("Later").resolvedTitle(strings) == "Later")
        #expect(ComposerSendOption.silent.resolvedImage != nil)
        #expect(ComposerSendOption.custom(id: "x", title: "X") {}.resolvedImage == nil)
        #expect(ComposerSendOption.custom(id: "x", title: "X") {}.image(Image(systemName: "star")).resolvedImage != nil)
    }

    @Test func deliveryRoundTrips() throws {
        let delivery = ComposerDelivery(isSilent: true, date: Date(timeIntervalSinceReferenceDate: 1000))
        #expect(try JSONDecoder().decode(ComposerDelivery.self, from: JSONEncoder().encode(delivery)) == delivery)
        #expect(ComposerDelivery.standard == ComposerDelivery(isSilent: false, date: nil))
    }

    @Test func theButtonKeepsItsSizeWithOptions() {
        func size(_ options: [ComposerSendOption]) -> CGSize {
            let configuration = ComposerSendButton.Configuration(isEnabled: true, isEditing: false, send: {}, options: options, deliver: { _ in })
            return UIHostingController(rootView: ComposerSendButton(configuration: configuration, theme: .standard))
                .sizeThatFits(in: CGSize(width: 300, height: 300))
        }
        #expect(size([]) == CGSize(width: 38, height: 38))
        #expect(size([.silent, .schedule]) == size([]))
    }

    // MARK: Suggested times

    private func calendar(_ timeZone: String, _ identifier: Calendar.Identifier = .gregorian) throws -> Calendar {
        var calendar = Calendar(identifier: identifier)
        calendar.timeZone = try #require(TimeZone(identifier: timeZone))
        return calendar
    }

    private func date(_ text: String, _ timeZone: String) throws -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        formatter.timeZone = try #require(TimeZone(identifier: timeZone))
        return try #require(formatter.date(from: text))
    }

    /// The times suggested in a time zone, written in that zone.
    private func presets(at now: String, _ timeZone: String, _ identifier: Calendar.Identifier = .gregorian) throws -> [ComposerSchedulePreset: String] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        formatter.timeZone = TimeZone(identifier: timeZone)
        let now = try date(now, timeZone)
        let calendar = try calendar(timeZone, identifier)
        return Dictionary(uniqueKeysWithValues: ComposerSchedulePreset.allCases.compactMap { preset in
            preset.date(after: now, calendar: calendar).map { (preset, formatter.string(from: $0)) }
        })
    }

    @Test(arguments: ["Europe/Rome", "America/Los_Angeles", "Asia/Kathmandu", "Pacific/Kiritimati", "Pacific/Pago_Pago", "UTC"])
    func ordinaryDay(timeZone: String) throws {
        // A Thursday.
        #expect(try presets(at: "2026-12-24 10:15:20", timeZone) == [
            .inOneHour: "2026-12-24 11:16:00",
            .thisEvening: "2026-12-24 18:00:00",
            .tomorrowMorning: "2026-12-25 09:00:00",
            .nextMonday: "2026-12-28 09:00:00",
        ])
    }

    @Test func calendarsWithOtherYearsAgree() throws {
        let expected = try presets(at: "2026-12-24 10:15:20", "Asia/Bangkok")
        for identifier in [Calendar.Identifier.buddhist, .islamicUmmAlQura, .hebrew, .japanese] {
            #expect(try presets(at: "2026-12-24 10:15:20", "Asia/Bangkok", identifier) == expected)
        }
    }

    @Test func eveningIsLeftOutWhenItIsNear() throws {
        #expect(try presets(at: "2026-12-24 16:59:00", "Europe/Rome")[.thisEvening] != nil)
        #expect(try presets(at: "2026-12-24 17:00:00", "Europe/Rome")[.thisEvening] == nil)
        #expect(try presets(at: "2026-12-24 23:30:00", "Europe/Rome")[.thisEvening] == nil)
        // An hour later is already the next day.
        #expect(try presets(at: "2026-12-24 23:30:00", "Europe/Rome")[.inOneHour] == "2026-12-25 00:30:00")
    }

    @Test func mondayIsAlwaysAnotherDayThanTomorrow() throws {
        // Sunday: Monday is tomorrow. Monday: a week later.
        #expect(try presets(at: "2026-12-27 10:00:00", "Europe/Rome")[.nextMonday] == nil)
        #expect(try presets(at: "2026-12-28 10:00:00", "Europe/Rome")[.nextMonday] == "2027-01-04 09:00:00")
        #expect(try presets(at: "2026-12-26 10:00:00", "Europe/Rome")[.nextMonday] == "2026-12-28 09:00:00")
    }

    @Test func clocksGoingForward() throws {
        // Rome, Sunday 29 March 2026: 2:00 becomes 3:00.
        let night = try presets(at: "2026-03-29 01:30:00", "Europe/Rome")
        #expect(night[.inOneHour] == "2026-03-29 03:30:00")
        #expect(night[.thisEvening] == "2026-03-29 18:00:00")
        #expect(night[.tomorrowMorning] == "2026-03-30 09:00:00")
        // The day before, at a time that doesn't exist on the next day.
        let before = try presets(at: "2026-03-28 02:30:00", "Europe/Rome")
        #expect(before[.tomorrowMorning] == "2026-03-29 09:00:00")
        #expect(before[.nextMonday] == "2026-03-30 09:00:00")
        let morning = try #require(ComposerSchedulePreset.tomorrowMorning.date(after: date("2026-03-28 09:00:00", "Europe/Rome"), calendar: calendar("Europe/Rome")))
        #expect(try morning.timeIntervalSince(date("2026-03-28 09:00:00", "Europe/Rome")) == 23 * 3600)
    }

    @Test func clocksGoingBack() throws {
        // Rome, Sunday 25 October 2026: 3:00 becomes 2:00, so an hour after 2:30 it is 2:30 again.
        let calendar = try calendar("Europe/Rome")
        let first = try date("2026-10-25 01:30:00", "Europe/Rome").addingTimeInterval(3600)
        let later = try #require(ComposerSchedulePreset.inOneHour.date(after: first, calendar: calendar))
        #expect(later.timeIntervalSince(first) == 3600)
        #expect(calendar.component(.hour, from: first) == 2)
        #expect(calendar.component(.hour, from: later) == 2)
        #expect(try presets(at: "2026-10-24 12:00:00", "Europe/Rome")[.tomorrowMorning] == "2026-10-25 09:00:00")
    }

    @Test func daysWithoutMidnight() throws {
        // Santiago, 6 September 2026: the day begins at 1:00.
        let before = try presets(at: "2026-09-05 23:30:00", "America/Santiago")
        #expect(before[.inOneHour] == "2026-09-06 01:30:00")
        #expect(before[.tomorrowMorning] == "2026-09-06 09:00:00")
        #expect(before[.nextMonday] == "2026-09-07 09:00:00")
        #expect(try presets(at: "2026-09-06 01:10:00", "America/Santiago")[.thisEvening] == "2026-09-06 18:00:00")
    }

    @Test func thePickerStartsAtTheNextMinute() throws {
        #expect(try ComposerScheduleSheet.earliest(after: date("2026-12-24 10:15:20", "UTC")) == date("2026-12-24 10:16:00", "UTC"))
        #expect(try ComposerScheduleSheet.earliest(after: date("2026-12-24 10:15:00", "UTC")) == date("2026-12-24 10:16:00", "UTC"))
    }

    @Test func presetTitles() {
        var strings = ComposerSendOptionStrings()
        strings.tomorrowMorning = "Domattina"
        #expect(strings.title(for: .tomorrowMorning) == "Domattina")
        #expect(Set(ComposerSchedulePreset.allCases.map(strings.title)).count == 4)
    }
}
#endif
