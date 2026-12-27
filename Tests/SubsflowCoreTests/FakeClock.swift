import Foundation
import Synchronization
import SubsflowCore

/// A clock that shows noon UTC on the day a test sets.
final class FakeClock: Sendable {
    private let day: Mutex<CalendarDay>

    init(_ day: String) { self.day = Mutex(.on(day)) }

    func set(_ day: String) { self.day.withLock { $0 = .on(day) } }

    func core(_ storage: InMemoryStorage = InMemoryStorage()) -> Subsflow {
        Subsflow(
            reader: FakeReader(), storage: storage, now: { self.day.withLock { $0.date } }, timeZone: { .gmt })
    }
}
