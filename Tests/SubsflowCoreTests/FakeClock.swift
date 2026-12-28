import Foundation
import Synchronization
import SubsflowCore

/// A clock that shows noon UTC on the day a test sets, or another hour.
final class FakeClock: Sendable {
    private let time: Mutex<Date>

    init(_ day: String) { time = Mutex(CalendarDay.on(day).date) }

    var now: Date { time.withLock { $0 } }

    func set(_ day: String, hour: Int = 12) {
        time.withLock { $0 = CalendarDay.on(day).date.addingTimeInterval(Double(hour - 12) * 3600) }
    }

    func set(_ time: Date) { self.time.withLock { $0 = time } }

    func core(_ storage: InMemoryStorage = InMemoryStorage(), timeZone: String = "GMT") -> Subsflow {
        Subsflow(
            reader: FakeReader(), storage: storage, now: { self.now }, timeZone: { TimeZone(identifier: timeZone)! })
    }
}
