import Foundation

/// Amounts are stored as text, because the database would round a decimal number.
extension Decimal {
    init?(stored text: String) { self.init(string: text, locale: storedLocale) }

    var stored: String { NSDecimalNumber(decimal: self).description(withLocale: storedLocale) }
}

private let storedLocale = Locale(identifier: "en_US_POSIX")
