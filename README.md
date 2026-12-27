<img src="assets/icon.svg" width="64" height="64" alt="">

# subsflow

Created in [T3 Code](https://t3.codes).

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
