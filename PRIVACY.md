# Privacy

Tally has no server, no account, no analytics and no ads. Your list lives on your device.

## What is saved

| What | Where |
|---|---|
| Subscriptions, your answers and edits, charges from your bank or files, and facts read from billing emails (service, price, dates, subject line) | `library.json` in the app's own container, with one previous version beside it |
| Mail app passwords, the SimpleFIN access link and a Claude API key | Your Keychain |

Email bodies are read in memory and thrown away. Account numbers in bank files are cut to their last four digits before anything is saved.

"Erase everything" in Settings deletes all of it. Removing one source deletes that source's data and password.

## Connections the app can make

Each one happens only after you set it up.

| Connection | What is sent | What comes back |
|---|---|---|
| Your mail server, over encrypted IMAP | Your address, the app password, and searches for billing emails | The senders and subjects of matching emails, then the bodies of the ones that look like billing |
| SimpleFIN | The access link you gave Tally | Account names and transactions. The link can't move money |
| Claude, from Anthropic | Names of businesses Tally doesn't know, with your own API key. Never amounts, dates, accounts or emails | Whether each is likely a subscription, and its category |

Anthropic's own terms cover what it does with those names, including how long it keeps them.

On devices with Apple Intelligence, Apple's on-device model can tidy the spelling of a business name. Nothing leaves the device for that.

Reminders are local notifications. Shortcuts and Siri can read your monthly cost and upcoming charges, only while the device is unlocked.

## For contributors

- Names, memos, accounts, file names, prompts and model output are private data. Don't log them.
- Test data must be made up. Never commit a real bank export, email or screenshot.
- A new connection needs the person's say-so and a row in the table above.
