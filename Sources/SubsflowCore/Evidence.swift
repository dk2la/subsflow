import Foundation

/// A Receipt, with what follows from it.
struct Evidence {
    enum Kind {
        /// Something was paid, even if the Receipt doesn't say how much.
        case charge
        /// A renewal that is still to come.
        case announcement(CalendarDay)
        /// Its price is what it will cost later.
        case trial
        case nothing
    }

    let source: Receipt
    let finding: Finding.ID
    let kind: Kind
    /// The day in UTC, so that devices in different time zones come to the same result. For an announcement, the day it
    /// arrived.
    let day: CalendarDay
    /// The day for the owner.
    let localDay: CalendarDay
    /// Whether the email says the day itself. Otherwise it is the day it arrived.
    let givesDay: Bool
    /// When the email arrived. Late if that isn't known, because then it can't show that something came first.
    let arrived: Date
    /// Nil if the Receipt doesn't give it and the owner didn't fill it in.
    let price: Money?
    /// The price before the owner corrected it, to compare with other Receipts.
    let readPrice: Money?
    let isPriceCorrected: Bool
    /// Nil if the Receipt doesn't give one that makes sense.
    let interval: RenewalInterval?
    /// As it was read, and as the owner corrected it.
    var amounts: Set<Money> { Set([readPrice, price].compactMap(\.self)) }

    var announcedDay: CalendarDay? { if case .announcement(let day) = kind { day } else { nil } }

    private init(_ corrected: CorrectedReceipt, timeZone: TimeZone) {
        let receipt = corrected.receipt
        source = receipt
        finding = receipt.findingID
        price = corrected.price
        readPrice = receipt.item.price ?? corrected.price
        isPriceCorrected = corrected.isPriceCorrected
        interval = receipt.item.renewal.flatMap { (1...999).contains($0.count) ? $0 : nil }
        givesDay = receipt.item.date != nil
        arrived = receipt.received ?? (receipt.item.date == nil ? receipt.date : .distantFuture)
        kind =
            if corrected.isTrial {
                .trial
            } else if let price, !(price.amount > 0) {
                .nothing
            } else if receipt.isAnnouncement {
                .announcement(CalendarDay(receipt.date, in: .gmt))
            } else {
                .charge
            }
        day = CalendarDay(receipt.occurred, in: .gmt)
        localDay = receipt.isAnnouncement ? CalendarDay(receipt.occurred, in: timeZone) : receipt.day(in: timeZone)
    }

    /// Oldest first, up to today.
    static func sorted(_ receipts: [CorrectedReceipt], today: CalendarDay, timeZone: TimeZone) -> [Evidence] {
        receipts.map { Evidence($0, timeZone: timeZone) }.enumerated()
            .filter { $1.localDay <= today }
            .sorted { a, b in
                a.element.sortKey == b.element.sortKey ? a.offset < b.offset : a.element.sortKey < b.element.sortKey
            }
            .map(\.element)
    }

    private var sortKey: (CalendarDay, Date, Date, UInt64) { (day, source.occurred, arrived, source.emailID.value) }
}
