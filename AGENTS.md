# Repository Instructions

Tally is a native SwiftUI app that finds and tracks subscriptions. Keep it local-first, private and easy to contribute to.

## Public Repo Rules

- Do not commit real financial data, bank exports, screenshots with personal spending, credentials, provisioning profiles, local machine paths, or private agent/session notes.
- Keep app secrets out of the client. Services such as SimpleFIN and Claude use credentials the person provides; never ship client secrets in this repo.
- Treat merchant names, memos, account names, file paths, model prompts, and model outputs as private user data. Aggregate counts and timings can be public logs; dynamic user data should be redacted or logged as private.
- `Config/Tally.xcconfig` holds public defaults. Use an ignored `Config/Local.xcconfig` for local signing and bundle ID.
- Run `xcodegen generate` after changing `project.yml` or adding files.

## Where Things Live

- `Core/Sources/TallyCore`: detection. Bank lines and emails in, subscriptions out. No network, no storage, no UI. `ServiceTable.swift` is the list of known services.
- `Core/Sources/TallySources`: Apple Mail's folder, mail servers, SimpleFIN, statement files, screenshots, name lookups, Keychain.
- `Core/Sources/TallyLibrary`: the saved list, the person's answers, totals, notices, exports.
- `Tally/App`: the store, navigation, reminders, shortcuts. `Tally/Screens`: one file per screen. `Tally/Shared`: theme and shared views.
- `TallyTests`: opening Excel files, the one reader that lives in the app. Every other test is in `Core/Tests`.

A person's answer always beats detection. Models may tidy names and add evidence, but rules decide what is a subscription.

## Build And Test

```sh
swift test --package-path Core
xcodegen generate
xcodebuild test -project Tally.xcodeproj -scheme Tally -destination 'platform=macOS' -derivedDataPath .build/derived
```

Launch a debug build with `-sample YES -screen calendar` to see a screen with made-up data. Screens are `home`, `calendar` and `settings`. `-plan Netflix` opens one subscription.

## Design Context - Tally

Warm, coral and loud: one strong colour, huge rounded type and real app icons, built like a real Mac and iPhone app. Do not go back to the earlier looks: Stone & Ember, Obsidian Ledger, the cream one with floating cards, pastel tiles, gradients and glows, or the plain white one with hairlines.

### What makes it Tally

- Every screen opens on a field of colour (`FieldPage`), with a rounded white sheet of everything else over its lower edge. Tally's own screens are coral. A subscription's page, and the form that edits it, are in the service's own colour (`Field.of`).
- The one thing a screen is about, an amount or a month, stands on the colour as big as it goes (`Headline`). Its details are one or two sentences under it.
- Tally counts, so counts are drawn in tally strokes: the next month on Home (`MonthStrip`), what was paid on a subscription's page (`PaidStrokes`), the past twelve months on Calendar (`YearStrip`), how often an unsure one has charged (`TallyMarks`), and the app icon. Strokes always stand for a number or a day. The only made-up ones are on the welcome screen, before there is anything to count.
- A charge that is coming carries its service's icon on top of its stroke (`ChargeStroke`), taller the more it takes.
- A service looks like its own app icon (`ServiceIcon`): its logo on its colour, calmed a little so that many sit together. A business Tally doesn't know gets a pale coral one with its first letter. On the calendar and the Mac's price wall (`PriceWall`) the same colour fills the whole block.

### Colour

- Coral is for the field, strokes, today, and the one main action on a screen. On the page, text and icons use the darker `coralText`. On top of coral goes `onCoral`, never white text.
- Views on a field take their colours from it: `ink` for text, `strong` for the main button, `soft` behind a second one. `TallyButtonStyle` does this by itself through the `field` environment value. Never use `Theme.Colors.ink` or `coralText` there.
- Text on a field keeps 4.5 to 1 for every service in `BrandTable`. `ServiceIcon.swift` darkens reds and blues until white text does, and gives yellows, oranges and light greens dark text of their own hue.
- Red means something went wrong or will be deleted, amber means a trial or a price rise.

### Structure

- Mac: system sidebar, toolbar and title bar, and a real Settings window. iPhone: system tab bar and navigation bar. Don't draw replacements for these. On coral, buttons in a phone's bar are tinted `ink`. Over a service's colour they use `BarButtonStyle`, which drops the system's glass: glass brightens the colour behind it, and white text gets lost on that. The field's colour runs on behind the bar, so nothing scrolls between its buttons.
- One main screen holds the list: on a phone Home is the total, what needs an answer and every subscription; on a Mac the list is the sidebar and the rest of the window shows Home, Calendar or the picked subscription. Don't bring back a separate Subscriptions or Sources screen.
- On the sheet, things are grouped by space and a `PageSection` title. Rows have a big icon and no lines between them. Only a table of charges has hairlines (`Rows`). No cards.
- A phone's Settings and every form in a sheet are a `FormPage`: the same coloured top, with a grouped `Form` as the sheet under it. The sidebar has a pale fill of its own, so the page's colour doesn't shine through.
- Settings, which holds the connected sources, and every form are in the `grouped()` look: white rows on `blush` on a phone, the system's own rows on `ground` on a Mac. Forms in a sheet use `SheetFrame`. On a Mac it has its own row of buttons, because the system's bar under a form turns bluish in the dark.
- The one filled panel is a question waiting for a yes or no.
- Home order: total, next month in strokes, "Worth a look" (a source that stopped, one question, notices, at most one offer), then the list on a phone and the price wall on a Mac.
- Say each thing once, in the place it can be acted on. A source is mentioned on Home only while it is read for the first time, when it needs the person, or as the one offer to connect an email.
- What a person can do to a subscription is a visible button on its page or in Edit. The right-click menu only repeats those. Removing one never asks first; it offers Undo for ten seconds (`RemovedNote`).
- Prices are said in a sentence ("a month, or $240 a year. Renews Jan 3, in 10 days."), not in a row of stat tiles.
- Status is coloured text next to what it is about, not a badge. A notice puts its sign on the corner of the service's icon.

### Details

- Colours, spacing and type come from `Theme`. Everything is in the system's rounded type, set once per window with `tallyType()`: black for the headline, heavy for titles and money, bold for names, regular for the rest. All of it follows the person's text size.
- No gradients, glows, drop shadows or hover lifts. Small text keeps 4.5 to 1 contrast in light and dark.
- Motion only shows a change: feedback at or below 0.20s, reveals at or below 0.40s, no bounce, nothing that repeats. Gate it with `Theme.Animation.whenAllowed(_:reduceMotion:)`. On a phone a subscription's page grows out of the icon that was pressed (`growsIntoPage`); the system handles that one, reduced motion included.
- Little copy. Errors appear where they happened, in plain words.
