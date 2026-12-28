# App shell design

The look is copied from the installed T3 Code (Beta) 0.1.17. Its web client is in
`Contents/Resources/app.asar`, under `apps/server/dist/client/assets`. File names below are from that build and
their suffixes change with each release. One CSS pixel is one point.

## Where the values come from

| Here | T3 Code source |
|---|---|
| `ThemeColor`: main area, sidebar, status | `ownerWindow-*.css`: `:root`, `:root:is(.dark)`, `[data-app-sidebar]` |
| `ThemeColor`: floating surfaces | `ownerWindow-*.css`: `.dropdown-glass`, `.dialog-glass`, `.dialog-backdrop` |
| `Radius` | `--radius: .5rem` and the `--radius-*` values derived from it |
| `TextSize` | `--text-2xs`, `--text-xs`, `--text-sm`, `--text-base`; dialog title `text-xl leading-snug` |
| `Metrics` | `--workspace-topbar-height`, `--sidebar-content-inset`, `--sidebar-row-content-inset`, `--chat-content-max-width`; breakpoints `sm` and `md` |
| `Buttons` | `ownerWindow-*.js`: classes for `data-slot="button"` |
| `ThemeMenu` | `ownerWindow-*.js`: `menu-popup`, `menu-item`, `menu-label`, `menu-separator`, `menu-shortcut` |
| `ThemeDialog` | `dialog-*.js`: `dialog-popup`, `dialog-header`, `dialog-panel`, `dialog-footer` |
| `ThemeTextField` | `ownerWindow-*.js`: `input-control` |
| `SidebarRows` | `main-*.js`: project folder row, thread card (`36 + 24` px high) and search field; list gap `gap-px` |
| `RowGroup` | `SettingsGroup-*.js`, and row padding from `settingsLayout-*.js` |
| `CommandMenuDialog`, `CommandRow`, `KeyCap` | `ownerWindow-*.js` and `main-*.js`: the command palette and its key caps |
| `ThemeToggle` | `ownerWindow-*.js`: `switch`, `switch-thumb` |
| Window buttons | desktop main process: `trafficLightPosition`, x 16 and centred in the top bar |

## Differences from T3 Code

- **Font.** T3 Code lists Inter after the system font, so on a Mac it shows San Francisco. The spec asks for
  Inter, so Inter 4.1 is bundled.
- **Menu blur.** SwiftUI has no backdrop blur with a chosen radius. Menus use the system's thinnest material
  under T3 Code's own surface colour.
- **Own choices.** T3 Code has no equivalent for the detail page's arrangement, its 24 px between sections and
  12 px row height padding, the sort button above the list, or for which status colour each Subscription state
  gets: Trial `info`, Active `success`, Cancelled `warning`, Ended `mutedForeground`. A confirmed Charge is
  `success`, an expected one is muted and has a Confirm button. The totals above the search field are our own
  too, and use the sidebar's existing text styles. They cover everything, whichever Category is chosen.
  Exporting is in the menu that adds things, because the list has no other general menu.
- **Notices.** Own choice: a group of rows below the summary, and `warning` text in place of the interval and
  Mailbox in the list, until the owner presses "Got it".
- **Day field.** T3 Code has no date field. On the Mac the box is ours and the picker inside is AppKit's; on the
  iPhone it is the system's compact picker.
- **Keyboard and selection.** Own choices: the ring around the row the keyboard is on (`primary` at 70%), the check
  mark and "3 selected" heading for selected rows, the peek panel (the menu surface, 480 × 560 px at most, or the
  lower 60% in one column) and the layout of the hotkey list.
- **Selecting by touch.** Own choice: the button beside "Sort by" turns every category icon into a box, and a tap
  then selects instead of opening, until the owner presses the cross. It also works with a mouse. With two selected,
  the heading shows "Merge…".
- **Merge dialog.** Own choice: a menu for each detail in which the two differ. It follows changes made while it is
  open, such as by a Scan, and says so.
- **Sync problem.** Own choice: below the list, only while the app isn't syncing.

Icons are Lucide, as in T3 Code. Licences for Inter and Lucide are in `Resources/Licenses`.

## Using it

- Take colours, text styles, radii and controls from `Sources/Design`. Screens don't define their own.
- A window's root view needs `.menuHost()` and then `.dialogHost()`, as in `ShellView`. After that,
  `ThemeMenu` and `.themeDialog(isPresented:)` work anywhere inside it.
- `PageLayout` is a page of the main area, with its top bar. Rows in a `RowGroup` get their space from `.rowPadding()`, and
  the ring for the keyboard from `.rowFocus(_:)`.
- `KeyDialog` asks for a key to a service, and `RemoveKeyDialog` removes one.
- `ThemeSelect` is a field that opens a menu, and `ThemeDayField` picks a calendar day.
- `Sources/Library` connects the screens to the core module. Screens read `Library.subscriptions`,
  `Library.usageBasedServices` and `Library.charges` and call its methods for changes; rules stay in the core.
- The `Workspace` of a window holds the search, filter, selection and open dialog. See "Actions and hotkeys".
- To try the app without touching real data, set `SUBSFLOW_STORE` in a debug build: `memory`, or the path of
  another store file.
- `Navigation` holds what one window shows: a Subscription or Usage-based Service, the settings, or neither.
  Views get it from the environment.
- `SettingsView` lists the groups of settings. A new group is its own view, made of a `RowGroup` with `SettingRow`s.

## Actions and hotkeys

`AppAction.all` lists everything the owner can do. The command menu, the hotkeys, the `?` list and the Mac menu bar
are all made from it. The code is in `Sources/Actions`.

**To add an action**, put it in the array for its feature, such as `receiptActions`. A new feature gets its own file
with its own array, and one more name in `AppAction.all`:

```swift
AppAction(
    title: "Dismiss", group: .receipts, icon: .close, hotkeys: [.key("d")],
    isAvailable: { $0.focusedFinding != nil }
) { workspace in
    if let finding = workspace.focusedFinding { workspace.attempt { try await … } }
}
```

- `title` and `hotkeys` must be unique; a debug build stops if they aren't. End the title in `…` if it asks something
  first.
- `isAvailable` hides it from the command menu, disables it in the menu bar and turns its hotkey off.
- Check a new hotkey against Linear's. The command menu needs none.

A choice in the settings is an action too, in `settingsActions`. On the Mac those are under "Reading and Reminders" in the
app's own menu.

**To add a screen to `G`**, add a case to `Screen`. Its `goToLetter` makes the action. Taken: `E` all, `N`
Entertainment, `W` Work, `T` AI Tools, `H` Home, `I` review list, `M` Mailboxes, `S` Settings.

**`Workspace`** is what one window's actions work on. Views get it from the environment.

- `targets` are the Subscriptions to act on: the selected ones, else the one the keyboard is on, else the open one.
  `targetService` is the same for a Usage-based Service, which can't be selected. `selected` is the selection alone.
- `focusedFinding` and `focusedUnreadable` are what the keyboard is on in the review list. While that list is open,
  `J`, `K` and `Enter` work there and `targets` is empty.
- `present { … }` shows a dialog, `choose(_:_:)` asks for one of several choices in the command menu's look, and
  `attempt { … }` does something that can fail and shows why if it does. Actions use these and not
  `.themeDialog`, because they can start from any screen.
- `open(_:)` and `go(to:)` change `Navigation`, which remains the one place that says what is shown.

**Undo** is in the core. A method that changes something for the owner calls `record` with a new
`UndoableChange.Kind` and what takes it back; one that changes several items records them as one step.
`undoTitle` names it. What a Scan or a passing renewal does isn't recorded. Steps are kept while the app is open.

Hotkeys without Command are off while a text field has the keyboard, and all of them while a menu or dialog is open.
On a keyboard with another alphabet, a key counts as the Latin letter in its place.

### Compared with Linear

Linear isn't installed here, so its `?` list has not been checked. This is what its public documentation says:

- **Confirmed:** `Cmd K`, `C`, `J` / `K` and arrows, `X`, `Shift` with arrows, `Cmd A`, `F`, `/`, `Cmd F`, `Cmd Z`,
  `Shift V`, `G` `I`, and `Esc` to clear a selection.
- **Only on KeyCombiner, a third-party list:** `Enter`, `Space`, `Esc` to go back, `E`, `S`, `G` `S`, `G` `E` and
  `G` `M` (Linear's "my issues", here Mailboxes).
- **Not found:** `?`.
- **Own choices:** `G` with `N`, `W`, `T` or `H`, and `D` to dismiss what the keyboard is on in the review list.

## Opening a Subscription from outside a window

Everything outside a window, such as a reminder or a widget, opens a Subscription with one link:
`SubscriptionLink(to: id).url`, which is `subsflow://subscription/<id>`. `SubscriptionLink` is in the core, so other
targets can make the links too, and the scheme is registered in `Info.plist`.

- **Widgets** give this URL to `widgetURL` or `Link`. The system starts the app if needed and passes the link to
  the window, which opens it through `Navigation.open`.
- **Code in the app that has no window** calls `LinkOpener.open`, as reminders do. A link that arrives while the app
  is still starting waits until there is a window.
- On the Mac, a link opens in a window that is already there, or in a new one if all are closed.

A link to a Subscription that no longer exists shows the list.

## Reminders

`core.reminders()` says which are due. `Reminders` hands them to a `ReminderCentre` whenever the `Library` reloads,
which includes changes from another device. It also holds this device's own on/off setting. A Subscription's own
choice is saved with the Subscription and syncs.

Debug builds never schedule real notifications: they use `DebugReminderCentre`, which only prints the days. Set
`SUBSFLOW_NOTIFICATIONS` to `allowed` or `denied` to try either answer. To get real reminders, build with
`-configuration Release`.

## Mailboxes and reading Receipts

- `Library.scans` holds the connected Mailboxes, their Scans and what waits for review. `Screen` lists the screens that
  take the place of a Subscription; setting `Navigation`'s `screen` opens one.
- `Library.openRouter` holds how this device reads Receipts, the OpenRouter settings, and the Receipts being sent one by
  one. Its settings are the group `ReadingSettingsGroup`.
- To try Mailboxes and the review list without an account or Apple Intelligence, also set `SUBSFLOW_FAKE_GMAIL=1`.
  Any address works with any app password or Composio key except `wrong`. Composio's sign-in opens example.com and
  succeeds after a few seconds. What an address starts with makes something go wrong: `broken` can't be Scanned,
  `ended` loses its connection, `slow` takes a minute to sign in, and `kept` can't be removed from Composio. OpenRouter
  is made up too: it takes any key except `wrong`, reads the Thai Receipt and fails on the Russian one. This is left out
  of release builds.

## Automatic Scans

The core decides everything: `mailboxesDueForScan()` says what to Scan now, `nextBackgroundScan()` when to ask the
system for time, and `scan(_:isAutomatic:)` what happens to a Receipt that can't be read at the moment. The gaps are an
hour after a Scan and 15 minutes after one that failed or that the owner stopped.

- **On opening** and on coming back, `Library.opened()` starts what is due. On the iPhone these Scans may finish after
  the owner leaves, as long as iOS allows. An interrupted one carries on the next time.
- **On the iPhone**, `BackgroundTime` asks for an app refresh (seconds) and a processing task (minutes), and
  `SubsflowApp` handles both. iOS decides whether and when they run, and cancels them when the time is up.
- **On the Mac**, macOS runs a check about every hour while the app is running, with or without a window. It Scans only
  if a day has passed. Nothing runs after the owner quits the app.
- A failure is shown in muted text on its Mailbox only (own choice). What the owner asks for takes the place of an
  automatic Scan of the same Mailbox.
- To try it, connect and Scan made-up Mailboxes with `SUBSFLOW_FAKE_GMAIL=1` and `SUBSFLOW_STORE` set to a file, then
  open the app again with `SUBSFLOW_HOURS_AHEAD=25`, which sets the clock ahead. Addresses that start with `fades` or
  `lapsed` then fail.

## Widgets

The widget is the target `SubsflowWidget`, in `Widget`. It is a separate process and never opens the store, because a
second process there could disturb syncing. Instead `Library` hands every change to `WidgetUpdater`, which saves a
`RenewalForecast` as a small file in the App Group. The store stays where it is.

- The core decides what the widget lists. `RenewalForecast.days` works out the coming days, so a passed renewal moves
  on without the app.
- The widget compiles the files it needs from `Sources`, listed in `project.yml`. Add a file there when it needs more.
- The small widget shows one Subscription, because the system gives it only one link. The others show as many as fit.
- Own choices: T3 Code has no widgets. They use the `card` colour and the list's text styles, and the end of a Trial is
  in the Trial's status colour.
- A store set with `SUBSFLOW_STORE` never reaches the widget. A build without an App Group shows "Not set up".

## Build

```sh
cd App
xcodegen generate
xcodebuild -project Subsflow.xcodeproj -scheme Subsflow -destination 'generic/platform=macOS' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Subsflow.xcodeproj -scheme Subsflow -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

The bundle id is a placeholder. Real values go in `Local.xcconfig`: see [docs/ICLOUD.md](../docs/ICLOUD.md).
