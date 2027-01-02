# Architecture

Nimbra for iOS is a SwiftUI app over [nimbra-core](https://github.com/nimbra-mail/core), the mail engine both Nimbra
apps share. The engine does the mail: accounts, sign-in, servers, the encrypted store, listing, sending. The app
shows it and keeps it current.

```
Features (SwiftUI screens)          Nimbra/Features/*, Nimbra/Design/*
        │  read state, call methods
AppModel (@Observable, main actor)  Nimbra/Model/AppModel*.swift
        │  engine(for:report:work:)
EngineHost                          Nimbra/Engine/EngineHost.swift
        │  BlockingWork: engine threads, off the main actor and the cooperative pool
MailEngine (protocol)               Nimbra/Engine/MailEngine.swift
        │
NimbraCore.Engine (Rust, UniFFI)    + KeychainSecretStore, SystemDNSResolver, EngineFolders
```

## The engine layer (`Nimbra/Engine/`)

- **`EngineHost`** owns the engine for the app's lifetime. `EngineHost.start()` opens it off the main actor in the
  app's own folders, with the app's Keychain and the system's DNS resolver; the engine keeps its folders for the
  process's life, so there is one per process. Every call goes through `call { engine in … }`, which runs it on an
  engine thread and maps what it throws to a `MailError`.
- **`BlockingWork`** runs those calls on a concurrent dispatch queue of their own. Every engine method blocks, some for
  as long as a server takes (a minute at most) and a change watch for its whole interval. Swift's cooperative pool
  must never block, so `Task.detached` would let a few slow servers stall the app; a serial executor would make a quick
  read of the store wait behind a slow refresh. The engine guards its own state, so calls run side by side.
- **`MailEngine`** is the list of engine calls the app makes, with `Engine`'s exact signatures (`Engine` conforms on its
  own). The app never names `Engine` elsewhere, so previews, the demo and tests run on `SampleEngine` or a test fake.
- **`MailError`** is what the app shows: signed out, offline, not found, the Keychain, the engine's own words for the
  rest, and `notConfigured` for a sign-in this build has no client id for.
- **`KeychainSecretStore`** (`Shared/`, also the extension's): generic passwords under one service (`com.riangle.nimbra`) in the app's own access group, named outright, the engine's service and
  account as the item's account, after first unlock, this device only, never synchronized. `NotFound` and real errors
  stay apart; errors carry a status code only, and nothing is logged.
- **`SystemDNSResolver`**: MX lookups through `DNSServiceQueryRecord` with a five-second timeout. No DNS-over-HTTPS.
- **`EngineFolders`**: `Application Support/Nimbra` (file protection `completeUntilFirstUserAuthentication`, excluded
  from backup) and `Caches/Nimbra`.
- **`OAuthConfig`**: the client ids from Info.plist (`Config/OAuth.xcconfig`), checked for shape, and each provider's
  redirect.

## AppModel (`Nimbra/Model/`)

One `@Observable` `AppModel` in the environment. Its stored state is in `AppModel.swift`; each area is an extension in
its own file:

| File                          | What                                                                        |
| ----------------------------- | --------------------------------------------------------------------------- |
| `AppModel.swift`              | State, `start()`, `engine(for:report:work:)`, `handle(_:)`, `reached(_:)`    |
| `AppModel+Accounts.swift`     | Accounts, the one shown, default, remove, Google/Microsoft sign-in, IMAP     |
| `AppModel+Mailboxes.swift`    | Listings: cached first, `refresh`, `loadMore`, counts, the split inbox       |
| `AppModel+Actions.swift`      | Read, star, Done, snooze: shown at once, undone when refused                 |
| `AppModel+Reading.swift`      | `open` (Preferences, messages cached first, mark read when due), files, remote images, Trash, Move to Inbox |
| `AppModel+Compose.swift`      | The composer (`Composer`): opening it, drafts saved once typing pauses, signatures, suggestions |
| `AppModel+ComposeHooks.swift` | What other areas call: `compose`, `startAnswer`, `openDraft`, `openMailto`, `startUnsubscribe`, `catchUpOutbox`, `outboxDeadline` |
| `AppModel+Templates.swift`    | Mail templates: the list, save (replaces the same name), rename, delete and Undo, what a composer gives and takes |
| `AppModel+Sending.swift`      | Send (held for the undo time, Undo in the toast), waiting for the connection, Send later, the toast (`show(_:undo:)`) and the held messages' toasts kept under it (`heldSendToasts`) |
| `AppModel+Protection.swift`   | What a message asks to be signed and encrypted with, read before anything is saved or sent; Find key; Send unencrypted |
| `AppModel+HeldDrafts.swift`   | Messages not saved to Drafts, closed or being written: kept on this iPhone (`HeldDraftStore`), said once, saved when they can be |
| `AppModel+HeldSends.swift`    | Send later messages due that cannot be protected: told once, opened off the list, `SendLaterLock` |
| `AppModel+Scheduled.swift`    | The Scheduled list: an account's or the Space's Send later messages, Send now, Change time, Cancel schedule |
| `AppModel+ScheduledWriting.swift` | A Send later message opened in Compose: it keeps its time, and never goes while it is written |
| `AppModel+Keys.swift`         | The accounts' keys and certificates, other people's keys (Settings › Privacy & Security › Keys), Add key |
| `AppModel+Search.swift`       | Search: one account, or every one of the Space from All inboxes; the device's matches at once, then each server's, a page at a time |
| `AppModel+RecentSearches.swift` | The last five searches gone through with, in a protected file on this device (`KeptList`), forgotten with the mail kept here |
| `AppModel+SearchHub.swift`    | Search's shelves before anything is typed (`SearchHub`): people, files of kept threads, drafts, and the mail read last (ids and times only, in a `KeptList`) |
| `SearchFilters.swift`         | Search's chips (From, Date, Has file, Unread, Trash and Spam) and the search words they stand for |
| `AppModel+AllInboxes.swift`   | All inboxes: every account's inbox merged, a page more as it scrolls         |
| `AppModel+Messages.swift`     | One row per message: its lists, what a message's row opens, and what follows a change to one |
| `AppModel+Categories.swift`   | Inbox categories: each account's style, "Always show in…", important mail only |
| `AppModel+AttachmentFlags.swift` | Paperclips on Gmail rows: asked in the background after a page lands, a run of 50 at a time, one call per account |
| `AppModel+Labels.swift`       | Labels: list, create, rename, delete, put on or take off, Move to            |
| `AppModel+Selection.swift`    | Selecting threads in a list: pick, Shift to extend, Select all (pages load), what the bar offers (`BulkOptions`) |
| `AppModel+BulkActions.swift`  | Actions on a selection as one job: batches through `applyMany`/`relabelMany`, progress and Cancel in the toast, failures put back, Undo as one inverse job |
| `AppModel+Blocking.swift`     | Block and unblock senders, the blocked list                                  |
| `AppModel+Gatekeeper.swift`   | Gatekeeper: who waits, Accept, Block and their Undo, each account's switch   |
| `AppModel+Filters.swift`      | Mail filters: their pages (`FilterForm`), the count, saving, Undo, mail already there, what arrived while closed |
| `AppModel+MailboxList.swift`  | Mailboxes' sections and counts, snooze times, the mailbox lists              |
| `AppModel+Refresh.swift`      | `refreshAll`, `stayCurrent` (watch or interval), `flush`                     |
| `AppModel+Push.swift`         | Push: the device, each account's registration and renewal, the extension's snapshot, nothing shown twice |
| `AppModel+Presentation.swift` | The add-account sheet and alerts                                             |
| `AppModel+Avatars.swift`      | Profile pictures' sources: their order and switches, kept by the engine      |
| `AppModel+AccountPictures.swift` | Account pictures: chosen, removed, as kept; Microsoft's Sign in again     |
| `AppModel+People.swift`       | People in Search (`searchPeople`) and the `with:` search a person runs       |
| `AppModel+Links.swift`        | Links to an email (`nimbra://message/…`): opened from anywhere, and copied  |
| `AppModel+Widgets.swift`      | The Home Screen widgets: what they show, Done and Undo from them, their links |
| `AvatarColors.swift`          | The colours picked behind initials: read once per address, shown at once when picked |
| `RowPeople.swift`             | Who a row names: the senders, or the recipients in Sent and Drafts          |
| `SignaturePictures.swift`     | A signature's picture: laid out, taken apart again to edit, added and shown |
| `SnoozeText.swift`            | A time typed in words (`parseSnoozeText`), in the app's language            |
| `SenderPictures.swift`        | Senders' pictures on screen: kept ones first, then the network, 4 at a time  |
| `ImapSetup.swift`             | 10 · IMAP setup's steps (its own `@Observable`, owned by the screen)         |

**Listings.** `listings[ListingKey(account:mailbox:)]` holds a mailbox's threads as far as they are listed. `show(key)`
loads what the device keeps (`cachedThreads`) and then `refresh(key)` brings it up to date (`refreshMailbox`, then the
rows again from the store, the mailboxes and the counts). `loadMore(key)` adds the next page. Any mailbox works the
same way: Starred, Sent or a label is `show(ListingKey(account: id, mailbox: .starred))`.

**Split inbox.** An account has it when the engine lists `.split` mailboxes (Gmail). The Inbox then has a strip of boxes (`CategoryStrip`): All
(the whole `.inbox`, `split == nil`, shown first and again after switching account), then Primary, Updates
(with Gmail's Forums and Social) and Promotions (`split.mailbox`), each with its unread count; any other account shows `.inbox` with no strip.
The strip folds to one line as the list scrolls (`CategoryStripBar`) and scrolls sideways only when its boxes do not fit (`CategoryStripLayout`).

**The phone's bar.** `MainTabView` hides the system's tab bar and draws its own over the pages, as that one cannot fold
into an icon: `PhoneTabBar` is its state, `PhoneTabBarView` draws it, and `TabBarGeometry`, `SpaceRow`, `SpaceRowScroll`
and `SpaceSlide` are its layout, scrolling and gestures without any UI (`Nimbra/App/TabBar/`). A page under it ends its
list with `clearsTabBar()`; a page that takes its place says `slidesTabBarAway()`. `DuoSplitView` keeps the system's. On the iPhone
(`barNamesFolder`) its pill is `FolderTabs`, the button named after the folder open, and `FolderPanel` the folders that
rise out of it (`AppModel+BarFolders` lists them); the upright Duo keeps the tabs.

**Accounts turned off.** `allAccounts` is every account, as Settings lists them; `accounts` leaves out the ones turned
off, whose every call that opens them the engine refuses. Anything that asks the engine for mail goes over `accounts` (or
`spaceAccounts`); only settings the engine keeps without opening the account go over `allAccounts`.

**Errors.** `engine(for: account, report: …) { … }` returns nil on failure and hands the error to `handle`: offline sets
`isOffline` (never an alert), a gone sign-in adds the account to `signedOut`, and `report: true` (what a person did)
sets `alert`. `reached(account)` clears both when a call got through to the server.

**Signing and encrypting** (`AppModel+Protection`, `AppModel+Keys`, `Protection`, `Seal`). A message goes out with all
the protection it asks for, or it stays in Compose. `Composer.protection` starts from the account's defaults, which
`ensureProtection` reads before anything is saved or sent (a Keychain that refuses stops both); From only ever adds to
it, and drafts carry it. `sealable` asks the engine's `protectionProblem` before every Send and Send later; what it
refuses is a `ProtectionBlock`, shown as a card. Less is only what the person taps: `SendWithout` holds for one sending
of exactly that message. A closed message that could not be saved comes back once (`unsavedComposers`); offline, or refused again, it is held
instead (`heldDrafts`, a file each with complete protection) until it is saved, sent or discarded, never reopened over and
over. The open message is written there too when Nimbra leaves the front or a save of it is refused (`keepOpenMessages`,
`keepAfterSave`), and the next launch offers once to open it (`offerKept`). A Send later message that cannot be protected when due stays on the engine's list: `checkHeldSends` tells of it, and
`openHeldSend` takes it off the list and opens it under the one `SendLaterLock` the due send takes too, so it is either
sent or opened. A signature reads as
trusted only by `MessageSecurity.seals`. Screens that show or take a secret are `coveredInSwitcher()`; passphrases live
in the screen's own state only, and key files are read in memory, up to a size, by `KeyFile`. What was decrypted stays
in the engine's store: notifications go through `withheld`, which keeps back the subject and words of anything not known
to have come in the clear, and attachments of encrypted mail are shared from memory (`AttachmentDownload`). Quick Look
takes only a file: `AttachmentFiles` writes it with complete protection and removes it as the preview closes.

**One row per message** (`AppModel+Messages`, `Preferences.conversations` off). A row's id is the engine's
(`isMessageRow`), handed back whole and never taken apart. Everything that reads what a row opens goes through
`MailEngine.thread(of:)`, which reads that message and never falls back to its conversation. Actions take the row's id as a
conversation's; a change that took the whole conversation (Snooze, Block) lists again (`relistMessages`). The engine keeps
none of these lists: offline there is what this run listed, else `Listing.isUnavailable` says so. Turning the setting on or
off forgets every list (`rowsGeneration`), so no page of the other kind lands.

**Inbox categories** (`AppModel+Categories`, `SplitCategory`). The engine's `mailboxes` say which categories an account
has (`splits`): none until a style is chosen, on Gmail too. Sort on Gmail too is
never turned on but by its own switch, after asking; the engine doesn't say when Gmail refused a move, so no words claim one.
A Microsoft account that tells of important mail only is not pushed: the extension can't tell which mail that is.

**Gatekeeper** (`AppModel+Gatekeeper`, `WaitingSender`, `Nimbra/Features/Gatekeeper/`). The engine leaves mail from people
the user doesn't know out of the inbox, its counts and `checkForChanges` by itself; `waitingMail` is who waits.
`GatekeeperLine` shows over an inbox and opens `GatekeeperView` where the layout gives a `GatekeeperPlace`; a mail opened
from there has `GatekeeperAsk` above it. An answer bumps `gatekeeperGeneration`, so an inbox refresh that started before it
lists the inbox again (`inboxRefreshed`). `GatekeeperSettings` has the switches. A Microsoft account that holds mail back is not
pushed: the extension can't tell who waits.

**Senders' pictures.** `SenderAvatar` draws `AvatarView`'s initials at once and tells `app.pictures` (`SenderPictures`)
while it is on screen, keyed by address, the mail's authenticity (passed on from the row or message as it is) and the
pixel size, with a `SenderPictureSlot` of its own: a picture is set in the slots of the avatars that show it, so no
other avatar redraws. One `cachedSenderPictures` read covers every avatar of a frame; the misses go to `senderPicture`,
at most four at a time, and are dropped once their avatar has gone. Each picture is decoded at its size on an engine
thread, then fades in. One that could not be asked for is asked again when the app is back in front or online. A
source changed in Settings looks up again what is on screen (a picture from a source turned off goes at once);
Privacy's clear forgets them.

**Staying current.** `RootView` runs `stayCurrent()` in a `.task` keyed on the scene being active and the account
shown: it refreshes everything, then waits on the account's `ChangeWatch` (or the interval when it cannot watch) and
refreshes again, until the task is cancelled. Going to the background flushes the engine inside a background task.

**Filters.** The engine keeps each account's filters and runs them in `checkForChanges`, which every check goes through
(in front, in the background, on a push), so mail a filter reads, archives or bins is never notified. A check comes after
the inbox was listed, so an account with filters is then listed again (`relistFiltered`), and `sweepFilters` runs once per
account after launch over what arrived while the app was closed. A filter's search is lines on its page: `FilterMatch`
writes and reads them (values are OR, lines are AND), and what fits no line is kept as typed. A Microsoft account with
filters (or whose filters could not be read) is not pushed, like one that tells of important mail only
(`pushTellsTooMuch`): the extension words its push and knows no filters. What filters say (saved, deleted with Undo)
shows over Settings while it is open (`settingsToast`); every other toast stays in the window.

**Push.** `AppModel+Push` keeps the push server in line with the notification settings: the device is registered when
iOS gives its APNs token (`AppDelegate`) and it, the environment or the Gmail mode changed, or a day passed; each
account whose notifications are on is pushed, renewed when less than three days are left or a renew push comes, and
stopped when its switch or notifications go off and before it is removed. The device's id and secret, and each
account's random hint and registration, are kept by `PushStore` (the secret in the Keychain). The Notification Service
Extension opens no engine: it reads `PushSnapshot` (shared Keychain) and calls `PushPeek.peekGraph`, then words the
notification as the app would (`PushAlert`: the same `acct:` id, in `userInfo`, so a tap opens the thread) and records
it in the App Group's `NotificationLedger`. For an account whose Microsoft push is live, the app's own check holds back
what it finds (`PushOwnership`) and shows only what the push has not shown ten minutes after the mail came. Gmail's push
is silent and runs the background refresh's work. Notify about: All folders (`Preferences.notifyAllFolders`) registers every pushed account again
(`syncPush(renewing:)`), and the registration keeps what it covers (`allFolders`, Microsoft's second subscription
`foldersSubscriptionID`). Microsoft's every-folder push is a silent wake (`"p":"f"`): the app checks that account and
shows only what was filed outside the inbox (`MailNotification.split`), holding the inbox's for its alert as any check
does.

**Sample data.** `SampleEngine` serves `SampleData` as the engine would. It backs previews
(`AppModel.sample()`), the unit tests' host app, and the debug-only `-SignedIn YES` demo launch for screenshots
(`-Present add-account` or `-Present other-address` also opens that sheet). Someone who signs in never sees it.

## Widgets (`NimbraWidgets/`, `Shared/Widgets/`)

The Home Screen widgets are the Mac's three. An extension cannot ask the app, as the Mac's do, nor open the engine's
store, so the app writes what they show:

- **`WidgetSnapshot`** (accounts and their unread, the newest conversations) is in the shared Keychain, as
  `PushSnapshot` is, never in a file. `AppModel.updateWidgets()` writes it each time the badge is set again, which
  covers leaving the app, the background refresh and a Gmail push, and has them drawn again only when it changed. A
  Microsoft push only runs the notification extension, so the widgets have that mail at the next refresh.
- **Done and Undo** are `WidgetPressIntent`, which iOS runs in the app, started in the background if need be. Before
  iOS 27 only a `LiveActivityIntent` does (`WidgetPressSessionIntent`), after which iOS 27 would wait three seconds. The
  conversation leaves the widget at once and is archived 8 seconds later, or as another is done or the app comes to
  the front, so Undo only lets go of it. It stays in the snapshot until the engine has taken it, so an app that iOS ended does it later.
- **Encrypted mail**: a conversation known to have come encrypted never shows its subject. For an account that has, or had, a
  key or a certificate, it shows only when known to have come in the clear.
- **Spaces**: with Spaces, the widgets are laid out by Space (`places`), unless set to go by account. Each shows every account, or the Space chosen in Edit Widget (`WidgetSpace`), named in it. The
  snapshot has every Space's accounts, and each widget keeps its own (`of(space:)`). A Space muted or kept off the
  badge shows only in a widget set to it.
- **Links**: `nimbra://inbox/<account>?thread=<id>&reply`, `nimbra://inbox?space=<id>` (`WidgetLink`).

## Adding a feature

1. **An engine call.** Add its exact signature from `NimbraCore.swift` to `MailEngine`, then give `SampleEngine` and
   `NimbraTests/FakeEngine` an answer. The compiler lists what is missing.
2. **Model.** Add `AppModel+<Area>.swift` with the methods, and the stored state the area needs in `AppModel.swift`
   (an extension cannot store). Call the engine through `engine(for:report:work:)`; use `reached` after a call that
   proved the server answers.
3. **Screen.** `Nimbra/Features/<Screen>/`, built from its Figma frame with the components in `Nimbra/Design/`.
4. **Tests.** Swift Testing in `NimbraTests`, on `FakeEngine` (`Fixture.app(engine)`).

What each upcoming area starts from:

- **Reading** (done): HTML in a locked-down `WKWebView` (`Features/Thread/Web/`: a Content-Security-Policy that
  blocks everything remote, the page's JavaScript off, a content rule list, no navigation, a non-persistent store;
  remote images only through the `nimbra-image:` scheme, which the engine's `fetchRemoteImage` answers: they load by
  default, as on the Mac (`loadImages`, Settings › Reading), or once allowed for a message;
  the Mac's `dark_mail.js` in a content world of its own), the reader (`blocks`) otherwise, attachments in protected
  temporary files for Quick Look and sharing, and `markReadAfterMs`.
- **Compose and sending** (done): the composer (`Composer`, `Features/Compose/`) opens from the tab bar, an answer
  (`startAnswer`), a draft (`draftForThread`, or `draft` by its id for one saved here) or a `mailto:` link
  (whose `from=` counts only when it is one of the user's own accounts that is on, or an alias of one: `ownSender`), and
  saves itself (`saveDraft`, which answers the draft's id and thread: Gmail moves a draft that is not a reply to a
  new thread at every save, so `savedDrafts` keeps every thread it was listed under). Send holds the
  message for the undo time (`queueSend`, `OutgoingSend`) with Undo in the toast; offline it waits and goes with
  `catchUp`, and an earlier run's mail comes back through `unsent`. Send later is `scheduleSend` and
  `sendDueWithReport`; the Sent copies an IMAP account kept are filed with `fileSentCopies` (`AppModel+SentCopies`);
  `suggestContacts` fills the recipient fields.
- **Signature pictures** (done): a signature is always saved with its picture's address (`nimbra-sig:…`, from
  `addSignaturePicture`), never the picture itself; Compose and the editor show `signatureHtmlShown`'s copy, with the
  picture as `data:`. A layout the editor doesn't make itself is edited as HTML.
- **Links to an email** (done): `nimbra://message/…` comes from other apps (`onOpenURL`) and from inside mail
  (`ThreadView`). A link is anyone's, so it is only read by `parseMessageLink` and only ever shows a conversation
  `findLinkedMessage` finds in the user's own accounts.
- **Mailboxes**: `mailboxes[account]` already lists them; `show(ListingKey(…))` lists any of them.
  `cachedAllInboxes` and `allInboxes` for All inboxes.
- **Snooze and notifications**: `snooze` and `snoozedThreads` are wired; `wakeDue`, `pendingWork`, `checkForChanges`,
  `badgeCount`, and background tasks.
- **Senders' pictures** (done): `cachedSenderPictures`, then `senderPicture` for the misses (`SenderPictures`), with
  the row's or message's `authenticity`; `avatarSources`/`setAvatarSources` behind Settings › Appearance › Profile
  Pictures; `clearAvatarCache` with Privacy's Clear.
- **Account pictures** (done): `setAccountPicture` (scaled first by `AccountPicture`), `clearAccountPicture`,
  `chosenAccountPicture`; `keptAccountPhoto` is what shows (chosen, provider's, own contact card, Gravatar) and
  `accountPhoto` asks the provider (`notAllowed`: Sign in again). The user's own mail asks `ownPicture(address:held:)`
  first: `.ownCopy` for Sent, Drafts and messages whose `ownCopy` is true, `.received(authenticity:)` otherwise.
- **Kept mail**: iOS keeps the engine's listing cache only, not the Mac's offline mail store and its background
  fill, so it has no "Keep mail on this iPhone for" window. Privacy & Security's "Mail on this iPhone" holds Clear.
- **Apple Contacts** (done): `SystemContacts` (off until turned on in Settings › Privacy & Security, the only time
  iOS is asked) reads the cards off the main actor (`DeviceContacts`) and hands them over with `setSystemContacts`
  at launch, back in front and after `CNContactStoreDidChange`; `clearSystemContacts` when switched off or access
  goes. Clear and signing out of the last account turn it off. A refusal or a failed read shows under the switch
  with Open Settings or Try Again.
- **People in Search** (done): `searchPeople` (at most three) while typing; picking one searches
  `peopleSearchQuery(address:)`, `with:` and the address, on every kind of account.
- **Settings**: `preferences`/`setPreferences`, signatures, Send new messages from (`setDefaultAccount`), `removeAccount`, signing in again
  (`signIn(with:again:)` for Google and Microsoft).
