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

Launch a debug build with `-sample YES -screen calendar` to see a screen with made-up data. Screens are `home`, `plans`, `calendar`, `sources` and `settings`.

## Design Context - Tally

Tally is the current design gate. Do not regress toward the prior Stone & Ember or Obsidian Ledger directions.

Locked direction: soft, light and dark polished, coral accent, cozy density, lively but tasteful motion.

Native translation choices:

- SF Rounded substitutes for rounded display/numeral typography.
- SF Pro substitutes for body typography.
- Native macOS title bars replace faux browser chrome.
- `ServiceTile` shows a brand's logo in its own hue, or its first letter when there is no logo.

### Visual System

- Window background: warm parchment in light mode, warm noir in dark mode.
- Surfaces: warm, rounded cards; avoid pure black/white and cold grey SaaS styling.
- Accent: coral for primary actions, active nav, progress, soon badges, and important highlights.
- Semantic colors stay distinct: warning amber, yearly blue, active green, destructive red.
- Radius: cards 24pt, smaller controls around 16pt, service tiles 28% of their size.
- Layout: 232pt sidebar, centered content with a 920pt max width, cozy spacing.

### Interaction And Motion

- Use `Theme.Animation.whenAllowed(_:reduceMotion:)` for motion gates.
- Keep quick feedback at or below 0.25s and standard reveals at or below 0.40s.
- Use critically damped interactive springs only; avoid decorative bounce.
- Do not add perpetual `repeatForever` motion.
- Use numeric transitions for changing numbers where appropriate.

### Component Conventions

- Sidebar: coral active pill, outline SF Symbols, one Add button, update status and settings gear in the footer.
- Home: monthly total, then questions, then notices, then the next 30 days, then charts. What needs an answer comes first.
- Lists: `ServiceTile`, name, badge, muted line, right-aligned rounded amount, all on one `listCard()`.
- Badges: active green, trial and price amber, question coral, ended neutral.
- Details: identity row with actions, facts, notices, then the charges and emails behind it.
- Calendar: month grid with coral today, paid days faded, a list below.
- Sheets: `SheetFrame` with one primary action. Errors appear in the sheet, in plain words.
