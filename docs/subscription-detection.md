# How detection works

Everything is in `Core/Sources/TallyCore`. It takes bank charges and billing emails and returns subscriptions, bills, questions, and what was left out and why. It is plain Swift with no network, storage or model, so the same input always gives the same answer.

## From charges and emails to a list

1. **`Descriptor`** turns a bank line such as `PAYPAL *SPOTIFY 402-935-7733 CA` into a business and the processor it went through.
2. **`ServiceCatalog`** matches the business to `ServiceTable.swift`. Each entry says whether the service sells subscriptions, sends bills, sells both or is everyday spending.
3. **`BillingEmailParser`** reads receipts, renewals, trials, price changes, failed payments and cancellations. An email counts as proof only when the mail provider confirmed the sender's domain.
4. **`PatternFinder`** looks for charges on a schedule, from weekly to every two years. It allows for weekends, short months, a missed month and changing prices, and can separate two plans at one business.
5. **`Judge`** weighs the evidence. The result is a subscription, a regular bill, a question for the person, or nothing.

`Library` in `TallyLibrary` then matches the results to the saved list. A person's name, price, date or yes-or-no answer always wins over detection, and "not a subscription" is remembered.

## Rules worth knowing

- A steady rhythm alone is never enough. Rent paid to a private landlord looks just like a small online service, so without a hint of what the business is, Tally asks.
- One charge from a service that only sells subscriptions counts straight away.
- A plan ends when its charges stop while the same account keeps showing newer ones. A quiet account proves nothing.
- A bank charge and its receipt are one payment.
- An email that could be about two plans at one company changes neither.

## Name lookups

Names the catalog doesn't know can be looked up. Apple's on-device model only tidies the spelling and suggests a category: in a trial of 20 names it called nearly everything a subscription, a gas station included. Claude's answer, if the person turned it on, counts as evidence next to the rest.

## Adding a service

Add a line to `ServiceTable.swift`. If its bank lines are unusual, add one to the table in `Core/Tests/TallyCoreTests`. Test data must be made up.
