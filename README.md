# Tally

Tally finds every subscription you pay for and warns you before each one renews. It's a Mac app that reads your billing emails and bank charges, works out what repeats, and keeps the list on your device.

- **Finds them for you.** Point it at Apple Mail, connect a mailbox or a bank, or drop in a bank file or a screenshot of your iPhone's Subscriptions page. Tally knows more than 300 services by name and spots the ones it doesn't know from how they charge.
- **Asks when it isn't sure.** One yes-or-no question at a time. Your answer sticks.
- **Says what changed.** Trials about to end, price rises, yearly renewals, failed payments, and anything that charges you after you cancelled.
- **Shows its work.** Every subscription lists the charges and emails behind it.

## Privacy

There is no Tally server and no account. Your list is one file on your device, and passwords are in your Keychain. [PRIVACY.md](PRIVACY.md) covers every connection the app can make.

## Install

Install the macOS app with Homebrew:

```sh
brew install --cask chountalas/tap/tally
```

Update it later with:

```sh
brew update
brew upgrade --cask tally
```

## Where Tally looks

| Source | What you need | What it adds |
|---|---|---|
| Apple Mail | One press. No password | Receipts, trials, price changes, cancellations, and the names behind Apple and PayPal charges, from every account you have in Mail |
| Gmail | Signing in on Google's page. Read-only | The same, from that account |
| Another mailbox (Gmail, iCloud, Yahoo, Fastmail, or any IMAP server) | An app password from your mail provider | The same, from one mailbox |
| Bank, through [SimpleFIN](https://bridge.simplefin.org) | A SimpleFIN account, which costs about $1.50 a month | Every charge as it lands, read-only |
| A bank file | A CSV, Excel, OFX, QFX or QBO export | Everything in the file |
| A screenshot | The Subscriptions page in your iPhone's Settings, in English | What it shows, for you to check before it is added |

Business names Tally has never heard of can be looked up with Claude, using your own API key. It's off until you turn it on in Settings, and only the names are sent.

## Build it yourself

You need Xcode 26.4 or later, [XcodeGen](https://github.com/yonaskolb/XcodeGen), and optionally SwiftLint.

```sh
git clone --recurse-submodules https://github.com/chountalas/tally.git
cd tally
xcodegen generate
open Tally.xcodeproj
```

Most of the work happens in the `Core` package, which builds and tests in seconds without Xcode:

```sh
swift test --package-path Core
```

To look around without connecting anything, choose "Look around first", or launch a debug build with `-sample YES`.

The code also builds for iPhone and iPad, but there is no release for them yet.

To sign with your own team, copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` and fill it in. Git ignores that file. Maintainers can find the release steps in [docs/releasing.md](docs/releasing.md), and [docs/subscription-detection.md](docs/subscription-detection.md) explains how detection works.

## License

MIT. Libraries, logos and trademarks belong to their owners; see [NOTICE.md](NOTICE.md).
