<img src="assets/icon.svg" width="64" height="64" alt="">

# subsflow

A personal iPhone and Mac app that finds Subscriptions in Gmail Receipts and keeps them in one list. Created in
[T3 Code](https://t3.codes).

- **Finds what you pay for.** It Scans the Gmail Mailboxes you connect, with an app password or through Composio, and
  shows what it found for you to confirm, correct or dismiss. Later Receipts keep the list up to date and tell you about
  price changes and Charges after cancelling.
- **Tracks the rest too.** Add Subscriptions and Usage-based Services by hand. See totals per currency, past Charges, and
  reminders before a Trial ends or a yearly renewal. There are widgets, links to cancellation pages and CSV export.
- **Private.** There is no server of our own. Receipts are read by Apple's model on the device, unless you choose
  OpenRouter with your own key. Data syncs through your private iCloud, and passwords stay in the Keychain. The app never
  changes or deletes email.

It needs iOS 27 or macOS 27, and is written in Swift and SwiftUI. [GLOSSARY.md](GLOSSARY.md) defines the terms,
[docs/PLAN.md](docs/PLAN.md) says how the app behaves, and [App/DESIGN.md](App/DESIGN.md) how it looks and is put together.

## Build the app

You need Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
cd App
xcodegen generate
open Subsflow.xcodeproj
```

Without any setup the app works on one device. [docs/ICLOUD.md](docs/ICLOUD.md) says how to set up iCloud sync, widgets
and, on the Mac, connecting Mailboxes. `swift test` in the root folder runs the tests of everything but the screens.

## Release to TestFlight

Every pull request runs the tests and builds both apps. Pushing a tag `vX.Y.Z` on `master` signs the iPhone app and
uploads it to TestFlight. A manual run of the TestFlight workflow signs and checks it without uploading. It needs:

| Name | Kind | What it is |
|---|---|---|
| `SUBSFLOW_TEAM_ID` | variable | Apple developer team id |
| `SUBSFLOW_BUNDLE_ID` | variable | The app's bundle id |
| `APP_STORE_CONNECT_KEY_ID` | variable | Id of the App Store Connect API key |
| `APP_STORE_CONNECT_ISSUER_ID` | variable | Issuer id shown above the list of keys |
| `APP_STORE_CONNECT_KEY_P8` | secret | The key's `.p8` file. A team key with the Developer role is enough |
| `IOS_DISTRIBUTION_P12_BASE64` | secret | Apple Distribution certificate with its private key |
| `IOS_DISTRIBUTION_P12_PASSWORD` | secret | Password of that `.p12` file |
| `IOS_APP_PROFILE_BASE64` | secret | App Store profile `Subsflow App Store`, for the app |
| `IOS_WIDGET_PROFILE_BASE64` | secret | App Store profile `Subsflow Widget App Store`, for the widget |

The certificate and the profiles last a year, until 28 December 2027. Then make new ones and replace the secrets.
A change to what
the app ids may do, such as a new capability, also makes the profiles invalid. Before a release that adds a kind of
record or a property, [deploy the CloudKit schema](docs/ICLOUD.md#deploy-the-schema).

## Detection tool

A Mac command line tool that Scans one Gmail Mailbox and prints the Subscriptions and Usage-based Services its
Receipts point to. It only reads email, and keeps nothing once it ends.

It needs Apple Intelligence turned on and downloaded, and an
[app password](https://myaccount.google.com/apppasswords) for the Google account, which needs 2-Step
Verification.

```sh
swift run subsflow-scan --address you@example.com --days 90
```

To judge how well Receipts are read, compare the on-device model with one from
[OpenRouter](https://openrouter.ai/models?supported_parameters=structured_outputs). Emails that look like
Receipts are then sent to OpenRouter, and only to providers that don't store them:

```sh
mkdir -p scans
swift run subsflow-scan --address you@example.com --days 90 --compare author/model > scans/comparison.txt
```

Git ignores `scans/`. If only one of the two is ready, the comparison starts with a warning and shows that one.

It asks for the app password, and for a comparison also the OpenRouter API key, without showing them. `--help`
lists the other options. The output describes real purchases, so don't commit it or paste it into an issue.

### Through Composio

Add `--composio` to sign in with Google instead of using an app password. It needs the project API key of a
free [Composio](https://dashboard.composio.dev) account.

```sh
swift run subsflow-scan --address you@example.com --days 30 --composio
```

It asks for the key without showing it, then opens Google's sign-in in the browser. Choose the same address:
any other is refused and disconnected. The next Scan uses the same connection, without signing in again.

Composio's servers hold the access, which covers the whole Mailbox, and emails pass through them. Subsflow only
reads. To end the access, delete the connected account in Composio.

Each email in the time range is at least one request. Composio's plan limits requests a month, and Gmail allows
about 300 emails a minute, so start with a short range.

## iCloud sync

[docs/ICLOUD.md](docs/ICLOUD.md) says how to set it up and check it on two devices.

## Test both connections

`swift test` skips the test that compares the two connections, because it needs a real Mailbox. It checks that
both return the same emails with the same Gmail message ids, and it only reads. To run it, save the app password
and the Composio API key in the Keychain once. Each command asks for the value without showing it:

```sh
security add-generic-password -s subsflow-connection-test -a app-password -w
security add-generic-password -s subsflow-connection-test -a composio-key -w
```

Then run the test, and allow it to read the two items when macOS asks:

```sh
SUBSFLOW_TEST_MAILBOX=you@example.com swift test --filter SubsflowConnectionTests
```

It compares the last 7 days. Set `SUBSFLOW_TEST_DAYS` for another number. A failure shows only counts, never
email.
