import Foundation
import Testing

@testable import SubsflowAdapters

@Suite struct EmailTextTests {
    private func text(_ source: String) -> String { MIMEMessage(Data(crlf(source).utf8)).readableText }

    @Test func htmlBecomesReadableLines() {
        let result = text(
            """
            Content-Type: text/html; charset="utf-8"
            Content-Transfer-Encoding: quoted-printable

            <html><head><title>x</title><style>p{color:red}</style></head><body><!-- hidden -->
            <p>Streamly&nbsp;Premium</p><table><tr><td>Total</td><td>&euro;9.99 =E2=9C=93</td></tr></table>
            <a href=3D"https://example.com/very-long">Manage</a> A&amp;B &#8364;1 &#x20AC;2 1 &lt; 2 soft=
             break</body></html>
            """)
        #expect(result == "Streamly Premium\nTotal €9.99 ✓\nManage A&B €1 €2 1 < 2 soft break")
    }

    @Test func nestedPartsPreferHTMLAndSkipAttachments() {
        let result = text(
            """
            Content-Type: multipart/mixed;
             boundary="outer=1"

            preamble
            --outer=1
            Content-Type: multipart/alternative; boundary=inner

            --inner
            Content-Type: text/plain

            Open in a browser
            --inner
            Content-Type: text/html
            Content-Transfer-Encoding: base64

            PGI+VG90YWw8L2I+ICQx
            Mg==
            --inner--
            --outer=1
            Content-Type: text/plain; name="notes.txt"
            Content-Disposition: attachment; filename="notes.txt"

            secret notes
            --outer=1--
            """)
        #expect(result == "Total $12")
    }

    @Test func plainTextIsUsedWhenThereIsNoHTML() {
        let result = text(
            """
            Content-Type: multipart/alternative; boundary=b

            --b
            Content-Type: text/plain

            Total: $12
            --b
            Content-Type: text/html

            <p> </p>
            --b--
            """)
        #expect(result == "Total: $12")
    }

    @Test func oldCyrillicCharsetsAreDecoded() {
        var source = Data("Content-Type: text/plain; charset=koi8-r\r\n\r\n".utf8)
        source.append(contentsOf: [0xFE, 0xC5, 0xCB])
        #expect(MIMEMessage(source).readableText == "Чек")
    }

    @Test func anEmailCutShortKeepsWhatArrived() {
        let result = text(
            """
            Content-Type: multipart/mixed; boundary=b

            --b
            Content-Type: text/plain

            Total: $12
            --b
            Content-Type: application/pdf
            Content-Transfer-Encoding: base64

            JVBERi0
            """)
        #expect(result == "Total: $12")
    }

    @Test(arguments: [
        ("=?UTF-8?B?0Kc=?= =?UTF-8?B?0LXQug==?=", "Чек"),
        ("=?UTF-8?B?0A==?=\r\n =?UTF-8?B?pw==?=", "Ч"),
        ("=?iso-8859-1?Q?Caf=E9_No._1?= receipt", "Café No. 1 receipt"),
        ("Plain = subject? yes", "Plain = subject? yes"),
        ("=?broken?X?abc?=", "=?broken?X?abc?="),
    ])
    func encodedHeadersAreDecoded(raw: String, expected: String) {
        let message = MIMEMessage(Data("Subject: \(raw)\r\n\r\n".utf8))
        #expect(message.header("subject") == expected)
    }

    @Test func malformedInputDoesNotCrash() {
        for source in ["", "\r\n", "Content-Type: multipart/mixed; boundary=\"\"\r\n\r\n--", "&#99999999999; &#xD800; <", ":::"] {
            _ = MIMEMessage(Data(source.utf8)).readableText
        }
        var nested = ""
        for _ in 0..<500 { nested += "Content-Type: multipart/mixed; boundary=b\n\n--b\n" }
        _ = text(nested)
    }
}
