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
- `Core/Sources/TallySources`: mail, SimpleFIN, statement files, name lookups, Keychain.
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

Warm, coral and soft, built like a real Mac and iPhone app. Do not go back to the earlier looks: Stone & Ember, Obsidian Ledger, or the cream one with floating cards, pastel tiles, gradients and glows.

### What makes it Tally

- Tally counts, so counts are drawn in tally strokes: the next month on Home (`MonthStrip`), times paid on a subscription's page (`TallyMarks`), charges per day on a phone’s calendar, the past twelve months above it (`YearStrip`), and the app icon. Strokes always stand for a number. Never use them as decoration.
- A service looks like its own app icon (`ServiceIcon`): white or black logo on its real colour. A business Tally doesn't know gets a plain tile with its first letter.
- Coral (`coral`) is for strokes, today, and the one main action on a screen. Text and icons use the darker `coralText`. On top of coral goes `onCoral`, never white text.

### Structure

- Mac: system sidebar, toolbar and title bar, and a real Settings window. iPhone: system tab bar and navigation bar. Don't draw replacements for these.
- One main screen holds the list: on a phone Home is the total, what needs an answer and every subscription; on a Mac the list is the sidebar and the rest of the window shows Home, Calendar or the picked subscription. Don't bring back a separate Subscriptions or Sources screen.
- Home, a subscription and Calendar sit straight on `ground` in a `Page`, grouped by space, a `PageSection` title and hairlines (`Rows`). No cards.
- Settings, which holds the connected sources, and every sheet are grouped `Form`s in the `grouped()` look: white rows on `blush` on a phone, the system's own rows on `ground` on a Mac. Sheets use `SheetFrame`.
- The one filled panel is a question waiting for a yes or no.
- Home order: total, next month in strokes, "Worth a look" (a source that stopped, one question, notices, at most one offer), then the list on a phone.
- Say each thing once, in the place it can be acted on. A source is mentioned on Home only while it is read for the first time, when it needs the person, or as the one offer to connect an email.
- What a person can do to a subscription is a visible button on its page or in Edit. The right-click menu only repeats those. Removing one never asks first; it offers Undo for ten seconds (`RemovedNote`).
- Prices are said in a sentence ("$19.99 a month", "Renews Jan 3, in 10 days. That's $240 a year."), not in a row of stat tiles.
- Status is coloured text next to what it is about, not a badge.

### Details

- Colours, spacing and type come from `Theme`. Titles and money are in heavy rounded type (`Theme.Typography`). Everything else uses system text styles. All of it follows the person's text size.
- No gradients, glows, drop shadows or hover lifts. Small text keeps 4.5 to 1 contrast in light and dark.
- Red means something went wrong or will be deleted, amber means a trial or a price rise.
- Motion only shows a change: feedback at or below 0.20s, reveals at or below 0.40s, no bounce, nothing that repeats. Gate it with `Theme.Animation.whenAllowed(_:reduceMotion:)`.
- Little copy. Errors appear where they happened, in plain words.
