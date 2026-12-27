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
