# Subsflow plan

A personal iPhone and Mac app that finds subscriptions in Gmail receipts and keeps them in one list. Terms are defined in [GLOSSARY.md](../GLOSSARY.md).

## What v1 does

### Main screen
- One list of all subscriptions, each showing the mailbox it was found in.
- Sorted by next renewal, soonest first. Can also be sorted by price or name.
- Category filters: Entertainment, Work, AI Tools, Home. Categories are suggested automatically and can be edited.
- Monthly and yearly totals of Active subscriptions and Trials, one per currency. A Trial counts at its regular price. Yearly prices are divided by 12 for the monthly total. Other intervals are converted in the same way, with 52 weeks or 365 days in a year. Sorting by price compares the monthly cost.
- Usage-based services are shown separately, with what was actually spent that month.
- Subscriptions can also be added by hand.

### Connecting Gmail
Several Gmail mailboxes. Each one uses either option, and you can switch at any time:

| | App password | Composio |
|---|---|---|
| Setup | Create a password in your Google account and paste it in | Add a Composio key, then sign in with Google |
| Who holds the access | Only your devices | Composio's servers |
| Needs | 2-Step Verification | A free Composio account |

### Scanning
- You start the first scan and choose its time range.
- Later scans run when you open the app and about once a day in the background. iOS decides the exact time. On the Mac the app must be running, but needs no window. There is also a "Scan now" button.
- Coming back to the app Scans again only if an hour has passed since the last Scan on any device.
- An automatic Scan that fails is tried again later and says so quietly on its Mailbox. If the on-device model can't be used at that moment, its Receipts are left for the next Scan, not put in the review list.
- The app never changes or deletes email.

### Reading receipts
You choose in settings:
- **On-device** (default): Apple's model, private and free. It doesn't support Thai or Russian.
- **OpenRouter**: your own key and choice of model. It receives only emails that look like receipts.

Receipts the on-device model can't read go to the review list, with a button to send that one email to OpenRouter. An optional setting, off by default, sends them automatically.

The key is shared by all your devices. The reader, the model and the automatic setting are chosen on each device, because each one decides whether email may leave it, and some have no on-device model. Only providers that don't store data are used, which rules out some models.

### Reviewing what was found
- New finds wait for you to confirm, edit or dismiss them. A dismissed one comes back only if the same service sends a new receipt. Older receipts found by a later scan don't bring it back.
- Receipts that couldn't be read can be filled in by hand. For something you already track, they count like any other receipt.
- Receipts for subscriptions you already confirmed update them automatically. Price changes are flagged.
- A Receipt counts for a renewal if it is at most a quarter of the interval away from it, and never more than two weeks: 7 days for a monthly renewal, 1 for a weekly one. One further away is a separate Charge, and the next renewal is counted from it.
- An email that only announces a renewal changes its date and price, but is no Charge. The renewal stays "expected" until a receipt or you confirm it. An email counts as an announcement if it arrives before the day it names has begun where you are. After a merge, it still counts for the details you kept from its side.
- Before confirming you can correct all details, including the day of the Charge.
- Your own changes win over Receipts dated up to that day. In a dialog, only what you changed counts as your change. Later Receipts change a price or interval only if they say something else than the Receipt before them.
- The same service in two mailboxes counts as two subscriptions, and you can merge them. You choose which details to keep where they differ.
- When you merge, two Charges of the same amount at most 3 days apart, one from each side, count as one, because it is most likely the same Charge seen in both mailboxes. For a weekly interval it is 1 day. Different amounts are always separate Charges. If both were really taken, you can say so while merging, and both stay. An expected Charge gives way to another one for the same renewal. The same goes for later Receipts.
- One-time payments are ignored.

### Tracking
- States: Trial, Active, Cancelled (still usable) and Ended. You cancel with the provider; the app records it and warns you if another charge arrives, until you have seen it. A charge on the day you cancelled counts as one after it, unless its email arrived before, or it is the renewal that was due. The end of a Trial isn't such a renewal, because you weren't paying yet. A receipt from after you cancelled is a Charge of its own, unless it is for the same amount on the same day as one from before.
- A period you paid for before cancelling stays usable to its end, whenever its receipt is found.
- A new trial of an Ended subscription is shown to you. It stays Ended until you change it.
- Undo takes back only what that step changed, and leaves alone what has been changed since, such as on another device.
- Past charges are kept. A renewal with no receipt is marked "expected".
- Reminders on the iPhone: 2 days before a trial ends and 7 days before a yearly renewal. Adjustable per subscription, and can be turned on for the Mac.
- Currencies: taken from the receipt, typed as a code when you correct or fill in a receipt, or chosen by you (EUR or USD) when adding by hand. Nothing is converted.

### Extras
Widgets, cancellation links and CSV export. A Mac menu bar item comes last, if at all.

## Design and hotkeys

**Design: an exact copy of T3 Code.** Same layout, colours, type, spacing, rows, menus and dialogs, in light and dark. Take exact values from the installed T3 Code app, not from memory. Its stock theme:

| | Light | Dark |
|---|---|---|
| Background | zinc-25 | `#000` |
| Raised surface | white | `#111` |
| Text | zinc-900 | neutral-100 |
| Muted text | zinc-500 | neutral-400 |
| Border | zinc-200 | white at 8% |
| Row hover | zinc-25 | white at 4% |
| Primary | `oklch(48.8% .217 264)` | `oklch(57.1% .21 264)` |

The font is Inter and the base corner radius is 8 px. Subscriptions take the place of threads, and Categories the place of projects. The iPhone app uses the same look, adapted to one column.

**Hotkeys: the same as Linear**, on the Mac and with a keyboard on iPhone. Check them against the list Linear shows for `?` when building; Linear's own list wins over this table.

| Key | Action |
|---|---|
| `Cmd K` | Command menu, with every action |
| `C` | Add a Subscription |
| `J` / `K` or arrows | Move down / up; with `Shift`, also select |
| `Enter` | Open |
| `Space` | Peek |
| `Esc` | Back or close |
| `X` | Select |
| `Cmd A` | Select all |
| `E` | Edit |
| `S` | Change state |
| `F` | Filter |
| `Shift V` | Sort |
| `/` or `Cmd F` | Search |
| `G` then a letter | Go to a screen, such as `G` `I` for the review list |
| `Cmd Z` | Undo |
| `?` | Show all hotkeys |

Single-letter hotkeys are off while typing in a text field.

## How it is built
- Swift and SwiftUI, one codebase, iOS 27 and macOS 27, English interface.
- Data syncs through your private iCloud. There is no server of our own.
- Passwords and keys are stored only in the Keychain and synced between your devices through iCloud Keychain. Email text is not stored, only the extracted details and a link to the original. The sender and subject of a receipt that couldn't be read are kept until it has been read, filled in or dismissed.

## Steps

1. **Test detection.** A small Mac tool scans one real mailbox and compares on-device with OpenRouter results. Done when both Gmail connections work and you agree the results are good enough.
2. **Screens.** Copy T3 Code's design and Linear's hotkeys, so no separate design round is needed.
3. **Build the core app.** List, filters, totals, adding by hand, and iCloud sync. Done when a change on one device appears on the other.
4. **Add scanning.** Both connections, both reading modes, the review list and background scans. Done when a real new receipt appears for review.
5. **Add reminders and extras.** Reminders, widgets, cancellation links and CSV export.

## What you need to provide
- Apple Intelligence turned on and finished downloading on the Mac. On 26 December 2026 it reported "model not ready".
- For app passwords: 2-Step Verification on each Google account.
- For Composio: a free account and API key.
- For OpenRouter: an API key.

## Risks
- **Detection may be poor**, especially on-device. Step 1 answers this before the app is built.
- **App passwords may be refused** for some accounts. Composio is the alternative.
- **Composio may change** its free plan or limits. App passwords are the alternative.
