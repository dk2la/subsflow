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
  12 px row height padding, or for which status colour each Subscription state gets.

Icons are Lucide, as in T3 Code. Licences for Inter and Lucide are in `Resources/Licenses`.

## Using it

- Take colours, text styles, radii and controls from `Sources/Design`. Screens don't define their own.
- A window's root view needs `.menuHost()` and then `.dialogHost()`, as in `ShellView`. After that,
  `ThemeMenu` and `.themeDialog(isPresented:)` work anywhere inside it.
- `Sources/SampleData` is temporary. Issue #7 replaces `SampleLibrary` with the core module.

## Build

```sh
cd App
xcodegen generate
xcodebuild -project Subsflow.xcodeproj -scheme Subsflow -destination 'generic/platform=macOS' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Subsflow.xcodeproj -scheme Subsflow -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

The bundle id is a placeholder. Pass `SUBSFLOW_BUNDLE_ID=…` to `xcodebuild` to set the real one.
