import SubsflowCore
import SwiftUI

/// Picks a calendar day, in a box like `ThemeTextField`. The picker inside is the system's own.
struct ThemeDayField: View {
    let label: String
    @Binding var day: CalendarDay
    @Environment(\.isCompactLayout) private var isCompact

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.large)
        picker
            .accessibilityLabel(label)
            .padding(.horizontal, inset)
            .frame(maxWidth: .infinity, minHeight: isCompact ? 36 : 32, alignment: .leading)
            .background(ThemeColor.fieldSurface, in: shape)
            .overlay { shape.strokeBorder(ThemeColor.input) }
    }

    #if os(macOS)
    private let inset: CGFloat = 6

    private var picker: some View {
        BorderlessDayPicker(day: $day, fontSize: isCompact ? 16 : 14).fixedSize()
    }
    #else
    private let inset: CGFloat = 0

    // The picker must work in the same calendar and time zone as `CalendarDay.date`, or it could land on the
    // day before or after.
    private var picker: some View {
        DatePicker(
            label,
            selection: Binding(get: { day.date }, set: { day = CalendarDay($0, in: CalendarDay.calendar.timeZone) }),
            displayedComponents: .date
        )
        .labelsHidden()
        .datePickerStyle(.compact)
        .environment(\.calendar, CalendarDay.calendar)
        .environment(\.timeZone, CalendarDay.calendar.timeZone)
        .environment(\.locale, Locale(identifier: "en_GB"))
    }
    #endif
}

#if os(macOS)
/// SwiftUI's picker always draws its own box, so this uses AppKit's. A click also shows a month to pick from.
private struct BorderlessDayPicker: NSViewRepresentable {
    @Binding var day: CalendarDay
    let fontSize: CGFloat

    func makeNSView(context: Context) -> NSDatePicker {
        let picker = NSDatePicker()
        picker.datePickerStyle = .textField
        picker.datePickerElements = .yearMonthDay
        picker.presentsCalendarOverlay = true
        picker.isBezeled = false
        picker.isBordered = false
        picker.drawsBackground = false
        // As in `CalendarDay.date`, or the picker could land on the day before or after.
        picker.calendar = CalendarDay.calendar
        picker.timeZone = CalendarDay.calendar.timeZone
        picker.locale = Locale(identifier: "en_GB")
        picker.target = context.coordinator
        picker.action = #selector(Coordinator.changed)
        return picker
    }

    func updateNSView(_ picker: NSDatePicker, context: Context) {
        context.coordinator.day = $day
        picker.font = NSFont(name: TextWeight.regular.rawValue, size: fontSize)
        if picker.dateValue != day.date { picker.dateValue = day.date }
    }

    func makeCoordinator() -> Coordinator { Coordinator(day: $day) }

    final class Coordinator: NSObject {
        var day: Binding<CalendarDay>

        init(day: Binding<CalendarDay>) { self.day = day }

        @objc func changed(_ picker: NSDatePicker) {
            day.wrappedValue = CalendarDay(picker.dateValue, in: CalendarDay.calendar.timeZone)
        }
    }
}
#endif
