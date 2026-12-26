# App Store listing

What goes into App Store Connect for **Nimbra Mail** (iOS App Version 1.0). English (U.S.).

Artwork is on the Figma file's **🍎 App Store** page: the header, the search results asset, the
iPhone and the iPad screenshots, each with its PNG export scale set. Export them, then flatten the alpha (App Store
Connect rejects images with an alpha channel):

```bash
magick in.png -background '#050508' -alpha remove -alpha off PNG24:out.png
```

## Header and Search Results

**Header asset** (3840 × 1646): `Header · 3840×1646 (Dark)`, exported @2x. Three iPhones (Thread,
Inbox, Mailboxes) on the aurora, the middle one centered so narrow crops keep it; the bottom fades
to the background under the name and Get button the App Store lays over it.

**Search Results asset** (3840 × 2560): `Search Results · 3840×2560 (Dark)`, exported @2x. The
headline and the same three iPhones. Optional: without it, search shows the first screenshots.

**Promotional text** (170 max, can change without a review):

> Gmail, Outlook and any IMAP account in one calm, native inbox. Split Inbox, snooze and reminders, and your mail kept on your iPhone. Free and open-source.

## App Information

| Field              | Value                          |
| ------------------ | ------------------------------ |
| Name (30)          | Nimbra Mail                    |
| Subtitle (30)      | Blazing fast mail. No bloat.   |
| Primary category   | Productivity                   |
| Secondary category | Business                       |
| Price              | Free                           |
| Copyright          | 2026 Riangle doo               |
| Marketing URL      | https://nimbra.me              |
| Support URL        | https://nimbra.me/help         |
| Privacy Policy URL | https://nimbra.me/privacy      |

**Keywords** (100 max, commas, no spaces; the name's words are indexed already):

```
email,gmail,outlook,imap,inbox,snooze,reminders,private,client,icloud,microsoft 365,open source
```

## Description (4000 max)

```
Nimbra is a calm, fast email app for iPhone and iPad. It opens in an instant, keeps out of your way, and keeps your mail on your device.

YOUR ACCOUNTS
Gmail and Google Workspace, Outlook.com and Microsoft 365 through their own sign-in pages, and any other address with its IMAP and SMTP servers, found for you or typed in. Use several at once.

SPLIT INBOX
A Gmail account's Primary, Updates and Promotions sit side by side as chips, each with its unread count, and threads fall under Today and Earlier.

THREADS THAT READ WELL
Earlier messages fold into one line each; the latest opens in full with its attachments. Done, Snooze, Reply and Forward float at the bottom of every thread.

SNOOZE AND REMINDERS
Later today, tomorrow, this weekend or next week, each with the time it comes back, or any date and time. Turn on "Only if nobody replies" and it becomes a reminder.

WRITING
Write from any account, with recipients as chips, a signature per account under what you write, and a formatting bar.

SEARCH, LABELS AND BLOCKING
Search any account, with the people you write to suggested as you type. File threads under labels, and send a sender's mail straight to Blocked.

PRIVATE BY DEFAULT
Nimbra talks straight to your mail provider, with no server of its own in between. Mail is kept encrypted on your device, and sign-ins live only in the Keychain. Remote images wait until you allow them, and scripts never run. Senders' pictures come only from the sources you turn on.

MADE FOR iOS
Liquid Glass, Dynamic Type, and light and dark throughout. When a list is empty, the aurora and a line for the day.

FREE AND OPEN-SOURCE
Nimbra is free software under the GPL, built in the open. It sends two anonymous counts (how many devices open it each day, and how many times), and you can turn them off in Settings.

Nimbra is also on Mac: nimbra.me
```

## What's New in This Version (version 1.0)

```
Nimbra for iPhone and iPad.
```

## Screenshots

Upload in this order. App Store Connect asks for **iPhone with Dynamic Island (medium display)**,
6.3″: 1206 × 2622 (the `Screenshots · iPhone 6.3″` section, `@3x`); it rejects the 6.9″ size
there. The 6.9″ set (1320 × 2868) is kept for a large-display slot. iPad 13″ is 2064 × 2752 (`@2x`).

| #   | iPhone 6.9″                 | iPad 13″               | Headline                          |
| --- | --------------------------- | ---------------------- | --------------------------------- |
| 1   | Inbox                       | Inbox                  | Blazing fast mail. *No bloat.*    |
| 2   | Thread                      | Thread                 | Threads that *read well.*         |
| 3   | Snooze                      | Snooze                 | Not now? *Snooze it.*             |
| 4   | Compose                     | Compose                | Write from *any account.*         |
| 5   | Mailboxes                   | Mailboxes (sidebar)    | Every account, *one place.*       |
| 6   | Inbox zero                  | Inbox zero             | Inbox zero, *every day.*          |
| 7   | Settings › Privacy          |                        | Private *by default.*             |

## App Privacy (the nutrition label)

From the README's Privacy and Telemetry sections. Nothing is used for tracking.

| Data type                       | Why                                    | Linked to you | Tracking |
| ------------------------------- | -------------------------------------- | ------------- | -------- |
| Usage Data › Product Interaction | Analytics (the anonymous open counts) | No            | No       |
| Identifiers › Device ID         | App Functionality (push token, push server) | No       | No       |
| Contact Info › Email Address    | App Functionality (a hash of a Gmail address, push server) | No | No |

Mail, contacts and sign-ins stay on the device and are not "collected" in Apple's sense (never
sent to us). Decide the last two rows before submitting: Apple counts data sent off the device to
the developer's server, hashed or not.

## App Review

- **Sign-in:** reviewers need a working account. Give a test Gmail or IMAP account in App Review
  Information (never a real one), or note that any IMAP address works.
- **Notes:** say the app is an email client, mail stays on the device, and push goes through a
  relay that never sees mail.
- **Camera and local network:** asked for only by Set up from my computer (first screen, and Settings › Backup › Scan a
  code), which reads the code Nimbra shows on a computer and fetches the settings from it.
- **Encryption:** not exempt. The engine brings its own standard encryption instead of the
  system's (rustls on aws-lc-rs with ML-KEM for TLS, SQLCipher for the store, ChaCha20-Poly1305),
  so `ITSAppUsesNonExemptEncryption` is `YES` and each build gets App Store Connect's export
  compliance questions: standard algorithms, mass market, no proprietary ones. France asks for an
  ANSSI declaration, uploaded under App Encryption Documentation; until one is filed, leave France
  out of availability. The US may want a yearly self-classification report to BIS (due in
  February) unless the public open source exempts it: confirm before the first February.
