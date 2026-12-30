# Privacy

Tally has no server, no account, no analytics and no ads. Your list lives on your device.

## What is saved

| What | Where |
|---|---|
| Subscriptions, your answers and edits, charges from your bank or files, and facts read from billing emails (service, price, dates, subject line) | `library.json` in the app's own container, with one previous version beside it |
| While Gmail is being read, which emails are already done, by the number Gmail gives each | `library.json`, until a check gets to the end |
| Mail app passwords, the key Google gives Tally when you sign in there, the SimpleFIN access link, a Claude API key and the permission to read Apple Mail’s folder | Your Keychain |

Apple Mail is read from its own folder on your Mac, only after you pick that folder, and never changed. Nothing is sent anywhere for that. Email bodies are read in memory and thrown away. So are screenshots, whose words your own device picks out. The account number a bank file gives for each line is cut to its last four digits before anything is saved. The description on each line is kept as the bank wrote it.

"Erase everything" in Settings deletes all of it, takes back every reminder, and removes the list a version before 0.2 may have left. Removing one source deletes that source's data and its password or permission.

## Connections the app can make

Each one happens only after you set it up.

| Connection | What is sent | What comes back |
|---|---|---|
| Your mail server, over encrypted IMAP | Your address, the app password, and searches for billing emails | The senders and subjects of matching emails, then the bodies of the ones that look like billing |
| Gmail, if you sign in with Google | The key Google gave Tally, and a search for billing emails | Your address, and the emails that match. The key can read email and nothing else |
| SimpleFIN | The access link you gave Tally | Account names and transactions. The link can't move money |
| Claude, from Anthropic | Names of businesses Tally doesn't know, taken only from bank lines, with your own API key. Never amounts, dates, accounts or anything from an email | Whether each is likely a subscription, and its category |

Removing a Gmail account, or erasing everything, also asks Google to cancel the key. Google then signs Tally out of that account on your other devices too. The same can happen when a sign-in stops after you said yes on Google's page: Tally then asks Google to cancel the key it was just given, unless that could sign out an account you already connected here. You can cancel it yourself in your Google account at any time. What Tally learns from Gmail stays on your device, and its use follows Google's [API Services User Data Policy](https://developers.google.com/terms/api-services-user-data-policy), including the Limited Use requirements.

Anthropic's own terms cover what it does with those names, including how long it keeps them.

On devices with Apple Intelligence, Apple's on-device model can tidy the spelling of a business name. Nothing leaves the device for that.

Reminders are local notifications. Shortcuts and Siri can read your monthly cost and upcoming charges, only while the device is unlocked.

## For contributors

- Names, memos, accounts, file names, prompts and model output are private data. Don't log them.
- Test data must be made up. Never commit a real bank export, email or screenshot.
- A new connection needs the person's say-so and a row in the table above.
