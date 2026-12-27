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
- **Day field.** T3 Code has no date field. On the Mac the box is ours and the picker inside is AppKit's; on the
  iPhone it is the system's compact picker.
- **Sync notice.** Own choice: below the list, only while the app isn't syncing.

Icons are Lucide, as in T3 Code. Licences for Inter and Lucide are in `Resources/Licenses`.

## Using it

- Take colours, text styles, radii and controls from `Sources/Design`. Screens don't define their own.
- A window's root view needs `.menuHost()` and then `.dialogHost()`, as in `ShellView`. After that,
  `ThemeMenu` and `.themeDialog(isPresented:)` work anywhere inside it.
- `ThemeSelect` is a field that opens a menu, and `ThemeDayField` picks a calendar day.
- `Sources/Library` connects the screens to the core module. Screens read `Library.subscriptions`,
  `Library.usageBasedServices` and `Library.charges` and call its methods for changes; rules stay in the core.
- To try the app without touching real data, set `SUBSFLOW_STORE` in a debug build: `memory`, or the path of
  another store file.
- `Navigation` holds what one window shows: a Subscription or Usage-based Service, the settings, or neither.
  Views get it from the environment.
- `SettingsView` lists the groups of settings. A new group is its own view, made of a `RowGroup` with `SettingRow`s.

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

- `Library.scans` holds the connected Mailboxes, their Scans and what waits for review. `Screen` lists the screens that
  take the place of a Subscription; setting `Navigation`'s `screen` opens one.
- `Library.openRouter` holds how this device reads Receipts, the OpenRouter settings, and the Receipts being sent one by
  one. Its settings are the group `ReadingSettingsGroup`.
- To try Mailboxes and the review list without an account or Apple Intelligence, also set `SUBSFLOW_FAKE_GMAIL=1`.
  Any address works with any app password or Composio key except `wrong`. Composio's sign-in opens example.com and
  succeeds after a few seconds. What an address starts with makes something go wrong: `broken` can't be Scanned,
  `ended` loses its connection, `slow` takes a minute to sign in, and `kept` can't be removed from Composio. OpenRouter is made up too: it takes any key except `wrong`, reads the Thai Receipt and fails on the Russian
  one. This is left out of release builds.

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
