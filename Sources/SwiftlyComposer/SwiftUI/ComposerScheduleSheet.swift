#if canImport(UIKit)
import SwiftUI

/// A time suggested for a scheduled message.
public enum ComposerSchedulePreset: Hashable, CaseIterable, Sendable {
    case inOneHour
    /// Today at 18:00.
    case thisEvening
    /// The next day at 9:00.
    case tomorrowMorning
    /// The first Monday after today, at 9:00.
    case nextMonday

    /// The suggested time, or `nil` when it isn't useful now: this evening when it is an
    /// hour away or less, and next Monday when that is tomorrow.
    /// - Parameters:
    ///   - now: The current time.
    ///   - calendar: Decides what the time is, with its time zone.
    public func date(after now: Date, calendar: Calendar) -> Date? {
        switch self {
        case .inOneHour:
            // An hour of real time, also while the clocks change, up to the full minute.
            let minutes = (now.timeIntervalSinceReferenceDate / 60).rounded(.up)
            return Date(timeIntervalSinceReferenceDate: (minutes + 60) * 60)
        case .thisEvening:
            guard let evening = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: now),
                  evening.timeIntervalSince(now) > 3600 else { return nil }
            return evening
        case .tomorrowMorning:
            return Self.morning(daysAfter: now, days: 1, calendar: calendar)
        case .nextMonday:
            // Weekdays count from Sunday (1) in every calendar.
            let days = (2 - calendar.component(.weekday, from: now) + 7) % 7
            guard days != 1 else { return nil }
            return Self.morning(daysAfter: now, days: days == 0 ? 7 : days, calendar: calendar)
        }
    }

    private static func morning(daysAfter now: Date, days: Int, calendar: Calendar) -> Date? {
        calendar.date(byAdding: .day, value: days, to: now)
            .flatMap { calendar.date(bySettingHour: 9, minute: 0, second: 0, of: $0) }
    }
}

/// A small sheet to choose when a message is sent: suggested times, or any date in the future.
/// ``ComposerSendMenu`` presents it for ``ComposerSendOption/schedule``.
public struct ComposerScheduleSheet: View {
    private let strings: ComposerSendOptionStrings
    private let onSchedule: (Date) -> Void

    @State private var now = Date.now
    @State private var date: Date?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone

    /// - Parameters:
    ///   - strings: The sheet's texts.
    ///   - onSchedule: Receives a date in the future; the sheet closes itself.
    public init(strings: ComposerSendOptionStrings = ComposerSendOptionStrings(), onSchedule: @escaping (Date) -> Void) {
        self.strings = strings
        self.onSchedule = onSchedule
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(ComposerSchedulePreset.allCases, id: \.self) { preset in
                        if let date = preset.date(after: now, calendar: zonedCalendar) {
                            presetButton(preset, date: date)
                        }
                    }
                }
                Section {
                    DatePicker(strings.date, selection: selection, in: Self.earliest(after: now)...)
                }
            }
            .navigationTitle(strings.scheduleTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(strings.cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(strings.confirmSchedule) { schedule(selection.wrappedValue) }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .task {
            // Times pass while the sheet is open.
            while (try? await Task.sleep(for: .seconds(15))) != nil { now = .now }
        }
    }

    private func presetButton(_ preset: ComposerSchedulePreset, date: Date) -> some View {
        Button {
            schedule(preset.date(after: .now, calendar: zonedCalendar))
        } label: {
            LabeledContent {
                Text(date, format: Date.FormatStyle(locale: locale, calendar: zonedCalendar, timeZone: timeZone)
                    .weekday().day().month().hour().minute())
            } label: {
                Text(strings.title(for: preset))
                    .foregroundStyle(.primary)
            }
        }
    }

    private var zonedCalendar: Calendar {
        var calendar = calendar
        calendar.timeZone = timeZone
        return calendar
    }

    /// The chosen date, never earlier than the next minute.
    private var selection: Binding<Date> {
        Binding {
            let earliest = Self.earliest(after: now)
            return max(date ?? ComposerSchedulePreset.inOneHour.date(after: now, calendar: zonedCalendar) ?? earliest, earliest)
        } set: {
            date = $0
        }
    }

    /// The first full minute after `now`.
    static func earliest(after now: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: ((now.timeIntervalSinceReferenceDate / 60).rounded(.down) + 1) * 60)
    }

    /// Passes the date on, or shows the times that are left when it has just passed.
    private func schedule(_ date: Date?) {
        guard let date, date > .now else {
            now = .now
            return
        }
        onSchedule(date)
        dismiss()
    }
}
#endif
