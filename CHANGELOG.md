# Nimbra for iOS changelog

What changes in the iOS app. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). The mail engine has its own, in [nimbra-core](https://github.com/nimbra-mail/core/blob/main/CHANGELOG.md).

## [Unreleased]

### New
- Labels and folders as a tree, on every kind of account, as on the Mac: in Mailboxes a label inside another is set in under it, and the arrow after a label folds the labels inside it. Touch and hold a label for Edit…, New label inside… and Delete label…. Edit label names it and, under Nest under, picks the label it goes inside, or Top level; the labels inside it move along, folds and all, on your mail server or in Gmail too (core 0.1.33).
- A paperclip on each message with files, as on the Mac: in a thread, a message that carries files shows the list's paperclip beside its time, folded or open, in the same place so nothing moves as it opens.
- iCloud+ custom domains can be added: when iCloud refuses an address on your own domain, Nimbra says iCloud signs it in with your iCloud address and opens the servers with the User name empty to type it, as on the Mac.
- JMAP on servers other than Fastmail's, such as Stalwart: an address whose domain (or its `mail.` server) has JMAP signs in over it with the password, or an app password or API key, in the password field. Use IMAP instead keeps the old way in; Sign in again asks for the same. Fastmail still takes an API token (core 0.1.30).
- iPad: keyboard shortcuts with a hardware keyboard, as on the Mac, listed in the menu bar and when ⌘ is held. R, A and F reply, reply all and forward; E is Done, H Snooze, ⌫ (also ⌦ and ⌘⌫) moves the thread to Trash, S stars, U marks unread or read, Z undoes; J and K (also ↓ and ↑) move to the next and previous thread, and the list scrolls to follow; Esc goes back from a thread shown on its own. ⌘N writes a new message, ⌘F searches, ⌘R checks for new mail. In Compose, ⌘↩ sends and Esc closes. Single keys never act while Compose, Search or Settings is open, and never take keys from text being typed.
- Send as: each account can send from its other addresses. From lists them under their account, and a reply starts from the address its message was sent to; mail from one carries it, with its name, in From, and goes out through its account. Settings › Account › Addresses lists them: a Gmail account's come from Gmail's Send mail as by themselves, and any other account can have addresses typed in (New address) and removed with a swipe (core 0.1.24).
- iPhone: Mailboxes has the account's picture at the top left, as the Inbox does; it opens Add account and Settings. Its top row is drawn as the Inbox's, so the picture, the title and the button on the right stay exactly in place between the tabs, and its cards line up with them on both sides.
- Sending: the Sending toast shows a bar that runs out with the undo send time set in Settings, beside Undo.
- iPhone: the Inbox shows every account's mail together (All inboxes, picked at the top of the account menu), each thread tagged with its account; the split inbox's chips show a category from every Gmail account. Picking an account shows its Inbox alone.
- iPhone: tapping the open tab again goes back to its first page, or scrolls its list up to the top.
- Search: an opened thread's subject comes into the bar as it scrolls away, and leaves as it comes back, as in the Inbox.
- Pull to refresh of Nimbra's own, in the Inbox, Mailboxes and every mailbox: a glass circle comes out under the bar as the list is pulled, a ring in the brand's colors drawing around it, with a tap when letting go would check; the ring spins while the mail is checked, then a check mark says "Up to date" or how many threads came in, and the list glides back up as it fades away. VoiceOver has a Check for new mail action.
- A thread's subject moves into the top bar once it has scrolled out of sight, on one line, cut short with "…" when it is too long. It rises into place out of a blur, and sinks away as the subject scrolls back.
- iPad: the sidebar, the list and the thread side by side, as designed for the iPad, in landscape and portrait. In portrait the sidebar floats over the list; its button hides the sidebar, then the list, to read a thread on its own. Welcome, Compose, Snooze and Inbox zero have their iPad layouts too.
- Foldable iPhones: open, the list and the thread sit on either side of the fold, with the tabs under them; closed, the cover screen keeps the iPhone's layout. Narrow Split View windows get a compact header and an icons-only tab bar. The layout follows the window's width, so a half-screen iPad window gets the two columns as well.
- Swipe a thread's row, as in Mail: right for Done, left for Snooze and Trash. A full swipe right marks it done and a full swipe left moves it to Trash, both with Undo; Snooze opens its sheet. One row stays open at a time, a tap closes it, and VoiceOver has the same actions. A mailbox's list swipes the same way where they apply: Trash everywhere, Done and Snooze in an inbox, and in Trash, Delete forever (asked first).
- Delete in a thread's action bar, between Snooze and Reply: Move to trash, with Undo, or Delete forever (asked first) for a thread already in Trash.
- New mail the moment it arrives, through Nimbra's push server (core 0.1.21's push). Outlook and Microsoft 365 notifications show the sender, subject and first words, read on the iPhone by a Notification Service Extension, and open the thread when tapped; Gmail's push wakes the app to check at once (Gmail's topic is set in `Config/Push.xcconfig`). Accounts with their own servers, and those signed in before push, stay on the background refresh. Push stops for an account whose notifications are turned off and before it is removed, and nothing shows twice: the app holds back what a push shows, and shows what a push missed ten minutes later.
- Yahoo and AOL addresses whose password is refused now say to use an app password, as Gmail addresses already did. The notice has a How? link to that provider's section of the help page on making one, in Another address and in Settings › Sign in again (core 0.1.20's `NimbraError.NeedsAppPassword`, which now names the provider).
- Cc and Bcc can be hidden again, as on the Mac: an arrow on the line between them folds them away while both are empty, so no recipient is ever hidden.
- Inbox zero's night moves, as on the Mac: now and then a star falls across it, and its stars glint one at a time. Both stay still with Reduce Motion.
- Senders' pictures over the initials, from Business Logos (on), Gravatar and Website Icons (off until turned on), in the order chosen in Settings › Appearance › Profile Pictures, only on mail that passed DMARC. Each says what it reveals. Clearing the mail kept on the iPhone clears them too. Thanks, [slukedev](https://github.com/slukedev).
- Account pictures: tap an account's picture in Settings to choose one, kept on this iPhone and never sent anywhere; × removes it. Otherwise the Gmail or Outlook photo shows (an Outlook account signed in before asks to sign in again for it). Your own mail wears your account's picture: Sent, Drafts and your replies always, received mail only when it passed DMARC. Thanks, [slukedev](https://github.com/slukedev).
- People in Search: up to three people you write with, as you type; picking one finds all the mail exchanged with them (`with:`). A person's picture shows only when their own mail passed DMARC. Thanks, [slukedev](https://github.com/slukedev).
- Apple Contacts, off until turned on in Settings › Privacy & Security, when iOS asks for access. The contacts are read on the iPhone and never sent anywhere: they suggest addresses, find people in search and give their photos (only on mail that passed DMARC), and the user's own card can give an account its picture. A refusal or a failed read says so with Open Settings or Try Again. Clearing the mail kept on the iPhone, or signing out of the last account, forgets them and turns it off. Thanks, [slukedev](https://github.com/slukedev).
- Settings › Composing, as on the Mac: Send new messages from (with more than one account), Undo send and Quote in replies.
- A paperclip after the subject on threads with files attached, as on the Mac. Gmail's rows are asked in the background once they are listed (core's `attachmentFlags`, 50 rows at a time, one call at a time per account), so the list never waits for it; IMAP rows already say.
- New signature in Compose's signature menu, which opens Settings' signature editor; the signature made there signs the message.
- A thread's notification goes away once it is read: read, marked Done or moved in Nimbra, the push's notification as well as Nimbra's own, with the badge following. Read on another device, it goes the next time Nimbra checks the inbox, in front or in the background. Only notifications shown before that check go, so a new reply to a thread read earlier stays; snoozes' returns stay too.

### Fixed
- Every message in a thread shows its time: today's the time, earlier ones the weekday, date and time, with the year for older mail, so two messages from one day no longer look alike. Rows show the year on mail from an earlier year.
- Every folder gets its unread count in Mailboxes, not only an account's first 8.
- In a label's mailbox, rows show their next label instead of none (every row there has the label itself).
- With nimbra-core 0.1.32: Gmail forwards show the forwarded message; iCloud+ custom domains are known from their mail servers; one unreadable message no longer stops an IMAP folder (large iCloud mailboxes) from loading.
- iPhone: All inboxes, and an account's Inbox opened from Mailboxes, show Inbox zero when they are empty, as the Inbox tab does, with its words following a pull to refresh.
- iPad: an empty All inboxes shows Inbox zero, as an empty inbox does, and keeps checking for new mail while it shows.
- Tapping a notification no longer sometimes closes Nimbra: iOS is told the tap was handled on the main thread, where it then updates the app's snapshot.
- Search: an open thread's subject sits level with Back, Star and More in the bar, on the iPhone and the iPad.
- iPad: the sidebar names each account by its full address, cut short with "…" when it does not fit.
- Compose: tapping a row's label (From, To, Cc, Bcc, Subject) does what tapping its field does: it focuses the field, or opens From's accounts.
- Inbox zero: pulling to refresh brings the "Inbox zero." title down with the list, so the chips never run into it.
- iPhone: in an open thread, a notice (Moved to trash, Undo) sits above the action bar instead of on it.
- Zooming into a message's original formatting no longer snaps back: zoomed in, the message keeps its place in the thread and pans inside it, and zoomed back out it is still again.
- iPad: the sidebar's list scrolls down to the line over Settings, and the lists' date headers line up with the list's title.
- iPad: the notifications prompt opens as a card in the middle of the screen instead of a sheet from the bottom.
- iPad: threads in All inboxes and the other mailboxes open when tapped, and the list stays in place: tapping a row no longer slides an empty page over it, and tapping it twice no longer hides it (the button before Done does).
- iPad: the thread's star turns amber once it is starred.
- iPad: the sidebar keeps the account shown highlighted under Accounts, beside its mailbox; All inboxes alone while it is picked.
- iPad: the list sits as far from the sidebar as from the thread, its rows' text as far in on either side, and Snooze's popover has as much space under its cards as beside them.
- All inboxes shows the date under its title rather than every account's name.
- A thread's subject leaving the top bar no longer jumps aside before it fades.
- The thread's action bar spaces its five actions evenly on the iPhone, instead of squeezing them into a small pill.
- Compose: Send's plane sits in the middle of its button, the signature menu comes up from the signature that was tapped, and address suggestions float over the fields below instead of pushing them down.
- New mail is noticed while the iPhone is locked: a push or background check that found the network resting (iOS wakes Wi-Fi and the radio only for its own networking) wakes it toward the account's server and checks once more, instead of failing as offline until the app is opened. Coming back to the app after "Offline" wakes it the same way.
- Compose's address suggestions have their lines edge to edge, as the fields above and below them.
- Notices such as Moved to trash and Undo no longer touch the tab bar: they float above it with the same gap the bar keeps from the bottom of the screen.
- Compose no longer repeats To, Cc or Bcc inside the field: an empty Cc or Bcc, and To once it has an address, show no placeholder, as the row already names them.
- Tapping a notification opens its thread in the Inbox, as a tap on its row does, also when the tap starts the app or the mail is in another split of the inbox or not listed yet (it is read from the server). Before, it could open nothing, or a sheet with two buttons to close it.
- Back in front after a while, Nimbra no longer stays "Offline" for minutes: a check that fails while iOS gives the app its network back is tried again as soon as the network is there, then every few seconds.
- The Inbox no longer says "Offline" when the app opens or comes back to the front: a check that fails while iOS hands the app its network is not shown. "Offline" shows when the iPhone has no network, or when the servers still cannot be reached after two more tries.
- A thread opened while iOS is still waking the network no longer says "This message could not be loaded.": the read wakes the network and tries again, waiting up to ten seconds. One that still fails is read again by itself once the connection is back, and the newest ten threads of the inbox are kept on the iPhone after each refresh, so they open without the network.
- The subject in a thread's top bar is readable over any mail: once it is there, the page scrolls under a firmer blur instead of the soft one, which let big headings in the mail show through it.
- The Inbox's and a mailbox's top bar are readable over the list: once it scrolls under them, it goes under a firmer blur, as a thread's bar does with its subject.
- Letting go of pull to refresh no longer drops "Release to check mail" onto the tabs for a moment.
- A busy mail service no longer shows as a failure: when Gmail asks to slow down (often right after signing in, while the first mail comes in), opening a thread, marking it read and the other actions wait and try again by themselves for about a minute (core 0.1.19's `NimbraError.Busy`), instead of "That didn't work" and "This message could not be loaded".
- The composer's rows are all the same height: From, To, Cc, Bcc and Subject line up, with or without addresses in them.
- Inbox zero no longer shows a thin line across the glow above the tab bar.
- Senders' pictures show for far more mail, from nimbra-core 0.1.16: iCloud and Yahoo mail now reads as verified, contact photos, Gravatar and website icons show unless a message failed DMARC (brand logos still need it to pass), and brands that publish their logo only on a subdomain get it. The names behind pictures are looked up at 1.1.1.1 over HTTPS (Encrypted DNS, on). Thanks, [slukedev](https://github.com/slukedev).
- Settings › Appearance › Profile Pictures lists Apple Contacts only while it is on in Privacy & Security, and it keeps its place in the order when hidden. Its row there reads "N contacts with an email address". Thanks, [slukedev](https://github.com/slukedev).
- A draft opened from Drafts and saved again keeps its quote exactly as it was, once, however many times it is saved: a draft written in Gmail keeps its "On … wrote:" line and formatting, and saves no longer add a wrapper and an empty line each time (core's `draftParts` and `messageHtmlQuoting`).
- Drafts shows what was last saved as soon as an edited draft is closed, also one saved in the background while typing, and a draft opens from the server's copy.
- A new message saved as a draft in Gmail opens again from Drafts: Gmail gives such a draft a new thread at every save, so a draft saved on this iPhone is opened by its draft id (core 0.1.14's `SavedDraft` and `draft`), from its row as listed before the save and after.
- Drafts saved on this iPhone are forgotten once sent, discarded or their account is removed, instead of being kept for the whole run.
- A draft that is gone (sent, discarded or trashed elsewhere) leaves Drafts when opened, which is listed again, rather than staying as a row that opens nothing. With core 0.1.13, drafts in Trash are no longer listed or counted in Drafts.

### Changed
- **Post-quantum encryption for mail connections** (nimbra-core 0.1.23). IMAP and SMTP use post-quantum key exchange (X25519MLKEM768) with servers that support it, as Gmail and Fastmail do, and the usual exchange with the rest. Checking mail after the app has sat idle (woken by a push, say) no longer fails as if offline (nimbra-core 0.1.22).
- All inboxes and the merged Inbox no longer tag each row with its account's domain, as on the Mac: a row shows its first label instead.
- Blocked senders: Unblock asks first, naming the address, and says what changes: their mail comes to the inbox and notifies again, while what was already blocked stays in the Blocked label.
- iPad: Inbox zero's line of the day sits below the horizon, in the middle of the ground under it.
- Add account is more inviting, on the iPhone and the iPad: Google, Microsoft and a mail tile fanned out over Welcome's glow, a serif "Add another inbox", and each provider as a card saying what it covers, with a spinner while it signs in. Its parts rise in one after another, and the iPad's sheet now says iPad.
- iPad: the sidebar floats on its own glass beside the list whenever it shows in landscape, as it does over Inbox zero, rather than as a column of the split view.
- iPad: in landscape, a sidebar button before Done in the thread's bar hides the sidebar and the list at once, leaving the thread on its own; the list's sidebar button now only shows the sidebar, rather than hiding one column at a time.
- A list loading for the first time shows the shapes of its rows, breathing quietly, instead of a lone spinner, and the rows fade in over them; on the iPad the thread column shows a thread's shape meanwhile. A quick load shows neither.
- iPad: the sidebar's header, the list's bar and the thread's bar sit on one line.
- iPad and the iPhone Duo fold a conversation's messages to lines, as the iPhone does, rather than into a card.
- An HTML message no longer opens empty and then jumps: its body loads before it shows (a short conversation's folded messages ahead of time, so they open at once), a few lines stand in for it if it takes a moment, and it unrolls once it has its height.
- A message's details card (tap "to …") unrolls under its header and rolls back up, the text below sliding with it, rather than sliding over the header.
- Opening or folding a message in a conversation is one smooth motion: its line stays where it is, the body unrolls under it and the messages below slide down, rather than the line fading into a new page and the thread jumping.
- A conversation's folded messages are single lines, as on the Mac: a line across, the avatar, the sender and the start of the message, its time and an arrow. Only a conversation of two or more folds; a message alone stays open. The details under a message's sender have an arrow of their own.
- All and Unread moved from above the Inbox list into the More menu (the three dots), beside Mark all as read.
- Opening a thread from the Inbox morphs the top bar's glass instead of swapping bars: the account turns into Back, Search into Star and More into the thread's More, while the title fades and the pages slide beneath; going back runs it in reverse, also with the edge swipe. The tab bar slides down out of the way as a thread opens (from the Inbox or Mailboxes) and springs back up as you return, and the thread's action bar sits exactly where the tab bar's pill was. With Reduce Motion both cross-fade.
- The tab bar has Inbox and Mailboxes, with Compose beside them: Snoozed left the bar, as it is already a mailbox in Mailboxes.
- The tab bar is iOS's own Liquid Glass bar: the selected tab is a glass lens that follows your finger, the bar shrinks as a list scrolls down, and Compose is the round glass button beside it.
- The thread's bar of actions shows Done, Snooze, Reply and Forward as icons only (VoiceOver still says each one).
- NimbraCore 0.1.15.
- The default account is no longer marked in Settings › Accounts: it is Send new messages from, in Composing.
