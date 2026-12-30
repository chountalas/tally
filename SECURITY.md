# Security

Please report problems through GitHub Security Advisories, not a public issue.

## What to look at

- **Files from outside:** CSV, OFX and Excel readers in `Core/Sources/TallySources`, and old `.xls` files through the `libxls` submodule. All have size limits.
- **Email:** anyone can send one. `BillingEmail` treats an event as proof only when the mail provider confirmed the sender's domain. Anything else can raise a question but never adds or changes a subscription.
- **Secrets:** `SecretStore` keeps passwords and keys in the Keychain. They must never reach `library.json`, a log or an export.
- **Exports:** calendar and spreadsheet files escape names, so one can't inject a formula or an event.
- **Connections:** IMAP over TLS, and Google, SimpleFIN and Anthropic over HTTPS. No others.

## Rules

- Never commit keys, tokens, certificates, provisioning profiles or `Config/Local.xcconfig`.
- Never ship a service's secret in the app. People bring their own.
- Keep the macOS sandbox on.
