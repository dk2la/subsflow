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

- `Library.scans` holds the connected Mailboxes, their Scans and what waits for review. `Screen` lists the screens that
  take the place of a Subscription; setting `ShellView`'s `screen` opens one.
- To try Mailboxes and the review list without an account or Apple Intelligence, also set `SUBSFLOW_FAKE_GMAIL=1`.
  Any address works with any app password except `wrong`, and one that starts with `broken` connects but can't be
  Scanned. This is left out of release builds.

## Build

```sh
cd App
xcodegen generate
xcodebuild -project Subsflow.xcodeproj -scheme Subsflow -destination 'generic/platform=macOS' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Subsflow.xcodeproj -scheme Subsflow -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

The bundle id is a placeholder. Real values go in `Local.xcconfig`: see [docs/ICLOUD.md](../docs/ICLOUD.md).
