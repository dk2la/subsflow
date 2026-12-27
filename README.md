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

It asks for the app password without showing it. `--help` lists the other options. The output describes real
purchases, so don't commit it or paste it into an issue.
