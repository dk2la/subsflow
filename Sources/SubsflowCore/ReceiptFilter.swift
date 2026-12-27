import Foundation

/// Decides which emails look like Receipts, so that only those reach a reader.
///
/// It leans towards letting an email through: a reader can still say that it isn't a Receipt, but a Receipt
/// rejected here is only noticed in `ScanReport.rejected`.
enum ReceiptFilter {
    enum Verdict {
        case receipt
        /// Could be a Receipt, if its text mentions an amount of money.
        case possible
        case other
    }

    /// Judges by sender and subject alone, so most email is never downloaded.
    static func verdict(on header: EmailHeader) -> Verdict {
        let subject = normalized(header.subject)
        if contains(subject, receiptSubjects) || contains(normalized(header.sender), billingSenders) {
            return .receipt
        }
        return contains(subject, possibleSubjects) ? .possible : .other
    }

    static func mentionsAmount(_ text: String) -> Bool {
        amount.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    // Words match from their beginning, so "invoice" also covers "invoices".

    private static let receiptSubjects = terms([
        // English
        "receipt", "invoice", "payment confirm", "payment receiv", "payment success", "payment process",
        "your payment", "you paid", "renewed", "renewal", "renews", "will renew", "auto renew",
        "subscription confirm", "subscription start", "subscription is active", "thanks for subscribing",
        "thank you for subscribing", "your trial", "your free trial", "trial start", "trial has started",
        "trial end", "trial is ending", "billing statement", "your bill", "you ve been charged",
        // Russian
        "чек", "квитанц", "счет", "оплат", "платеж", "подписк", "списан", "продлен", "пробн",
        // Thai
        "ใบเสร็จ", "ใบกำกับภาษี", "ใบแจ้งหนี้", "ชำระเงิน", "สมัครสมาชิก", "ต่ออายุ", "ทดลองใช้",
        // German, French, Spanish, Portuguese, Italian, Dutch, Polish
        "rechnung", "quittung", "zahlung", "abonnement", "facture", "recu", "paiement", "factura", "recibo",
        "suscripcion", "fatura", "pagamento", "assinatura", "fattura", "ricevuta", "abbonamento", "factuur",
        "betaling", "faktura",
    ])

    private static let billingSenders = terms(["receipt", "invoice", "billing", "payments"])

    private static let possibleSubjects = terms([
        "subscri", "membership", "plan", "premium", "payment", "order", "purchase", "welcome", "thanks",
        "thank you", "confirm", "billing", "statement", "usage", "upgrade", "renew", "trial", "charge", "price",
        "заказ", "покупк", "добро пожаловать", "спасибо", "тариф", "คำสั่งซื้อ", "ยินดีต้อนรับ", "ขอบคุณ",
    ])

    /// A number next to a currency symbol or code.
    private static let amount: NSRegularExpression = {
        let currency =
            #"(?:\p{Sc}|\b(?:USD|EUR|GBP|CHF|JPY|CNY|INR|RUB|THB|TRY|PLN|SEK|NOK|DKK|CZK|HUF|AUD|CAD|NZD|SGD|HKD"#
            + #"|BRL|MXN|IDR|MYR|VND|PHP|KRW|ILS|AED|ZAR|UAH|KZT|GEL|AMD|RSD|Rp|zł|kr|руб|บาท)\b\.?|บาท)"#
        return try! NSRegularExpression(pattern: #"\#(currency)\s*\d|\d\s*\#(currency)"#)
    }()

    private static func contains(_ text: String, _ terms: [String]) -> Bool {
        terms.contains { text.contains($0) }
    }

    private static func terms(_ words: [String]) -> [String] {
        words.map { word in
            let term = String(normalized(word).dropLast())
            // Thai is written without spaces, so its words can start anywhere.
            let isThai = word.unicodeScalars.contains { (0x0E00...0x0E7F).contains($0.value) }
            return isThai ? String(term.dropFirst()) : term
        }
    }

    /// Lowercase words without accents or punctuation, with a space before and after each.
    private static func normalized(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        return " " + folded.split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " "
    }
}
