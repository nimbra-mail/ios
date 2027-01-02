<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset=".github/assets/icon-dark.png" />
    <img src=".github/assets/icon-light.png" alt="Nimbra" width="128" height="128" />
  </picture>

  <h1>Nimbra for iOS</h1>

  <p><strong>Blazing fast mail. No bloat.</strong></p>

  <p>
    A native email app for iPhone, and the companion to <a href="https://github.com/nimbra-mail/desktop">Nimbra for Mac</a>, written in SwiftUI with Liquid Glass.<br />
    Split inbox, snooze, signatures per account, and your mail kept on your iPhone.
  </p>

  <p>
    <img src="https://img.shields.io/badge/iOS-26%2B-black?style=flat&logo=apple" alt="iOS 26 or newer" />
    <img src="https://img.shields.io/badge/Swift-6-f05138?style=flat&logo=swift&logoColor=white" alt="Swift 6" />
    <img src="https://img.shields.io/badge/UI-SwiftUI-8b7cff?style=flat" alt="SwiftUI" />
    <img src="https://img.shields.io/badge/status-early-555?style=flat" alt="Early" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0-3da639?style=flat" alt="GPL-3.0 license" /></a>
    <a href="https://nimbra.me/discord"><img src="https://img.shields.io/badge/chat-Discord-5865F2?style=flat&logo=discord&logoColor=white" alt="Discord" /></a>
  </p>

  <p>
    <a href="#features">Features</a> ·
    <a href="#get-it">Get it</a> ·
    <a href="#privacy">Privacy</a> ·
    <a href="#telemetry">Telemetry</a> ·
    <a href="docs/development.md">Development</a> ·
    <a href="CONTRIBUTING.md">Contributing</a> ·
    <a href="https://nimbra.me/discord">Discord</a>
  </p>
</div>

<p align="center">
  <img src=".github/assets/showcase.png" alt="Nimbra on iPhone: three screens under the line Blazing fast mail, no bloat. A conversation, the inbox with its split inbox chips and the floating glass tab bar, and the mailboxes with every account." />
</p>

## Features

Nimbra for iOS is early, and every feature below runs on the same mail engine as the Mac app.

- **Your accounts.** Gmail and Google Workspace, Outlook.com and Microsoft 365 through their own sign-in pages, and any other address with its IMAP and SMTP servers, found for you or typed in. Several at once, and one you don't need for now can be turned off. A Microsoft account can also open the shared mailboxes it has access to.
- **Split inbox.** A Gmail account's Primary, Updates and Promotions as chips, each with its unread count, and threads grouped by when they came: Today, Yesterday, This week, Last week, then by month and year. Other accounts have one inbox.
- **Threads that read well.** The subject in Geist, its lines balanced as on the Mac, earlier messages folded into one line each, the latest in full with its attachments. Long web links have a compact confirmation with the complete address available before opening.
- **One tap for the usual.** Done, Snooze, Trash, Reply and More float at the bottom of every thread, and arrows at the top go to the next one. When several people got the email, Reply asks whether to answer one or all.
- **Snooze and reminders.** Later today, tomorrow, this weekend or next week, each with the time it comes back, or any date and time; **Only if nobody replies** makes it a reminder.
- **Writing.** From any account, recipients as chips, the signature under what you write, and a formatting bar.
- **Templates.** Keep the messages you write often: add one while you write, or start a new message with it from Templates, among the mailboxes.
- **Search, labels and blocking.** Search any account, file threads under labels, and send a sender's mail straight to Blocked.
- **Gatekeeper.** Turned on for an account, the first mail from someone you don't know waits for you to accept or block them, out of your inbox and without notifying.
- **Group mail by sender.** Turned on in Settings › Lists and swipes, the conversations with one person or service share one row, to read, move or put away together.
- **Starred senders.** Turned on in Settings › Lists and swipes, new mail from the people you pick gets a star, and with Starred first their mail sits at the top of the inbox.
- **Filters.** Sort new mail as it arrives: skip the inbox, mark as read, star, label, move or bin it. Make one from a message or in Settings, and see how much mail it catches before you save it.
- **Every account in one place.** The button at the bottom names the mailbox open: tap it, or slide up from it, for the other mailboxes and the labels, with their counts. Touch and hold the round button beside it to go to another account, or to all of them together. In a list of several accounts, each email says whose it is. The inbox opens where you left it, including All inboxes. On an open iPhone Duo in portrait, each mailbox and conversation fills the screen, and Mailboxes, with the accounts, opens over the list.
- **Inbox zero.** The aurora and a line for the day when a category is empty. Pull down to check for new mail, even at Inbox zero.
- **Senders' pictures.** Business logos, Gravatar and website icons over the initials, from the sources you turn on, in the order you choose. Your own mail shows your account's picture: one you choose, or your Gmail or Outlook photo.
- **People in search.** The people you write with, before and as you type; pick one for all the mail exchanged with them.
- **Search at hand.** People, recent files, drafts and the emails you read last are there before you type, by your thumb.
- **Search filters.** From, date, files and unread are one tap away, and your last searches stay on this iPhone.
- **Your language.** Nimbra speaks 25 languages, the same as on the Mac, and follows your iPhone's language or the one you pick for it in Settings.
- **Liquid Glass and Dynamic Type.** The tab bar, the actions and the formatting bar are the system's glass; text follows the size you set; light and dark throughout.

## Get it

Nimbra for iOS isn't on the App Store or TestFlight yet. To try it, build it with Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen) on a Mac:

```sh
brew install xcodegen
xcodegen
open Nimbra.xcodeproj
```

Run the `Nimbra` scheme on an iOS 26 simulator. Any address with an IMAP password works right away; Google and Microsoft sign-in need client ids of your own first. [Developing Nimbra for iOS](docs/development.md) has that, the sample mail for screenshots, and how to build against your own copy of the mail engine. No Rust is needed: the engine comes prebuilt from [nimbra-core](https://github.com/nimbra-mail/core).

## Privacy

- **Your mail stays on your iPhone.** Nimbra talks straight to your mail provider, with no server of its own in between. For new mail the moment it arrives, Nimbra's push server is told this iPhone's push token and, per account, an opaque random id and a hash of the address (Gmail) or Microsoft's subscription id; it never sees your mail or keeps a token. The notification's words are read on the iPhone.
- **Secrets in the Keychain.** Sign-ins and passwords live only in the Keychain (after first unlock, this device only, never synced), and mail in the engine's encrypted store, excluded from backups: never in `UserDefaults`, logs or the repo.
- **Your own resolver.** Finding an address's servers asks the system's DNS, never a DNS-over-HTTPS service.
- **Senders' pictures, on your terms.** Brand logos show only on mail proven to come from its sender (DMARC), the other pictures on any mail that did not fail it, and all are kept encrypted on the iPhone. Each source says what it reveals, in Settings › Appearance › Profile Pictures:
  - **Apple Contacts** (on, once Apple Contacts is): the photo on a person's card, read on the iPhone and never sent anywhere.
  - **Business Logos** (on): a company's own logo (BIMI), from its domain.
  - **Gravatar** (off until you turn it on): Gravatar gets a hash of the sender's address, which can be matched to it, and your IP address.
  - **Website Icons** (off until you turn it on): the sender's company website sees your IP address. Never asked of personal mail providers.
- **Account pictures stay here.** A picture you choose for an account is kept encrypted on the iPhone and never sent anywhere.
- **Apple Contacts, only if you want it.** Off until you turn it on in Settings › Privacy & Security, which is when iOS asks. Your contacts are read on the iPhone, kept encrypted there and never sent anywhere; turning it off forgets them. Contact photos show on mail unless it failed DMARC.
- **Telemetry: two anonymous counts, nothing else.** See [Telemetry](#telemetry) for exactly what is sent and how to turn it off.

## Telemetry

Nimbra counts two things, anonymously: how many iPhones and iPads open it each day, and how many times it's opened. Each time Nimbra comes to the front, it sends this one event to [PostHog](https://posthog.com), hosted in the EU:

```json
{
  "api_key": "<Nimbra's PostHog project key: public, and can only send events>",
  "event": "app_opened",
  "distinct_id": "<random, new for every event>",
  "properties": {
    "first_today": true,
    "app_version": "1.0",
    "os": "ios",
    "os_version": "26",
    "$process_person_profile": false,
    "$geoip_disable": true
  }
}
```

- `os` is `ios` (an iPad's too), as the desktop app's are `macos`, `windows` and `linux`, and `os_version` is the iOS major version.
- `first_today` is true on the first open of the day on that device. Counting those gives daily users; counting every event gives opens. The day of the last open is kept on the device and never sent.
- `distinct_id` is random and new every time, so two opens can't be linked to each other or to you. `$process_person_profile: false` tells PostHog to keep no profile, and `$geoip_disable: true` to skip working out where you are.
- **Never sent:** your name, your addresses, your accounts or which providers you use, anything about your mail (senders, subjects, counts, labels), what you do in the app, crash data, or any ID that lasts beyond one event.
- **Turn it off** in **Settings › Privacy & Security › Anonymous usage counts**. Nothing is sent from debug builds, test runs, builds made without `NIMBRA_POSTHOG_KEY` (any build you make yourself), or while you're offline.

[`Nimbra/Background/UsageCounts.swift`](Nimbra/Background/UsageCounts.swift) is all of the code, and its tests fail if the event ever carries anything more.

## Documentation

- [Developing Nimbra for iOS](docs/development.md): building, sign-in, the engine, tests and where things live
- [Architecture](docs/architecture.md): the layers, and where a feature plugs in
- [CONTRIBUTING.md](CONTRIBUTING.md): what a good change looks like, and the commit style

## Contributing

Bug fixes are welcome; for anything bigger, start a discussion first. [CONTRIBUTING.md](CONTRIBUTING.md) has how to
run it, what a good change looks like, and the commit style ([Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/)).
Found a security problem? Report it privately: see [SECURITY.md](SECURITY.md).
Questions or ideas? Talk to us on [Discord](https://nimbra.me/discord).

## License

Nimbra is free software, licensed under the GNU General Public License v3.0 or later ([LICENSE](LICENSE)), with an additional permission for app stores ([APP_STORE_EXCEPTION.md](APP_STORE_EXCEPTION.md)): anyone may ship Nimbra or a fork through the App Store, Google Play or the Microsoft Store, as long as its source stays available under the same license. Versions released before this change were MIT ([docs/license-history/MIT-LICENSE.txt](docs/license-history/MIT-LICENSE.txt)).
