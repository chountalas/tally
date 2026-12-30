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
- `Core/Sources/TallySources`: Apple Mail's folder, mail servers, SimpleFIN, statement files, name lookups, Keychain.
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

## Design

Warm, coral and loud: one strong colour, huge rounded type and real app icons, built like a real Mac and iPhone app. Follow the screens that are there; each shared view explains itself in the code.

- Don't go back to the earlier looks: Stone & Ember, Obsidian Ledger, cream with floating cards, pastel tiles, or plain white with hairlines.
- Colours, spacing and type come from `Theme`. No gradients, glows, drop shadows, cards or stat tiles.
- Tally strokes always stand for a real number or day, never decoration.
- Text on coral uses `onCoral`, never white. Small text keeps 4.5 to 1 contrast in light and dark.
- Use the system's sidebar, toolbar, tab bar and Settings window. Don't draw replacements.
- Motion only shows a change, never bounces or repeats, and respects reduced motion.
- Removing a subscription never asks first; it offers Undo.
