# Developing Nimbra for iOS

How to build and run the app, sign in with Google and Microsoft in your own build, work on the engine beside it, and where the code lives. [Architecture](architecture.md) explains the layers, and [CONTRIBUTING.md](../CONTRIBUTING.md) what a good change looks like.

- [Getting started](#getting-started)
- [Sign-in](#sign-in)
- [Working on the engine](#working-on-the-engine)
- [Tests](#tests)
- [Layout](#layout)

## Getting started

Requirements: a Mac with Xcode 26 or newer and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
xcodegen
open Nimbra.xcodeproj
```

Run the `Nimbra` scheme on an iOS 26 simulator. To sign in with Google or Microsoft, fill in the OAuth client ids first (see [Sign-in](#sign-in)); another address works without them. In a debug build the launch argument `-SignedIn YES` starts on built-in sample mail instead (for screenshots), and `-Present add-account` or `-Present other-address` opens that sheet at launch. `-Present settings -SettingsScreen profile-pictures` (or `account`, `privacy`, and the others in `SettingsRoute.atLaunch`) opens a screen of Settings, `-AccountPicture chosen` gives the work account a chosen picture, and `-Present search -SearchQuery mi` opens Search with People. `-AppleContacts on|limited|denied|failed` sets the demo's Apple Contacts (off by default). `-SampleSpaces YES` adds a third sample account and the Mac's three sample Spaces (Work, Personal, Side project), Work shown. `-Templates none` starts with no mail template, in place of the five sample ones. `-Widgets YES` has the Home Screen widgets show the sample mail (once the app has left the screen). `-Gatekeeper YES` turns Gatekeeper on for the work account, with four people waiting.

Run `xcodegen` again after adding, moving or removing files: `Nimbra.xcodeproj` is generated from `project.yml` and not committed.

The mail engine, [nimbra-core](https://github.com/nimbra-mail/core), is a Swift package that Xcode resolves from its GitHub release (pinned in `project.yml`), with the engine prebuilt as `NimbraFFI.xcframework`: no Rust needed. To change the engine and the app together, see [Working on the engine](#working-on-the-engine).

## Sign-in

Google and Microsoft sign in on their own pages (OAuth with PKCE, in the system's sign-in sheet), with the app's own client ids. They are public (an iOS client has no secret) but not in the repo: copy the example and fill it in.

```sh
cp Config/OAuth.example.xcconfig Config/OAuth.xcconfig   # gitignored
```

- **Google**: Google Cloud console › APIs & Services › Credentials › an **iOS** OAuth client for the bundle id `com.riangle.nimbra`. Set `GOOGLE_IOS_CLIENT_ID` to its Client ID and `GOOGLE_REVERSED_CLIENT_ID` to its iOS URL scheme (the id reversed, `com.googleusercontent.apps.…`).
- **Microsoft**: Azure portal › App registrations › Nimbra › Authentication › add the mobile redirect URI `msauth.com.riangle.nimbra://auth`. Set `MICROSOFT_CLIENT_ID` to the Application (client) ID.

Run `xcodegen` and build again after changing it. A value left empty (or a build without the file) keeps that button, which then says sign-in isn't set up in this build. The sign-in sheet is ephemeral: it neither reads nor leaves the browser's cookies, so each account is the one you sign in to on the page.

## Push

New mail arrives at once through Nimbra's push server (`https://push.nimbra.me`, the [push](https://github.com/nimbra-mail/push) repo; the engine's side is `docs/push.md` in nimbra-core). The app and its Notification Service Extension (`NotificationService/`, `com.riangle.nimbra.NotificationService`) are signed for team `62TSR9B3L6` with automatic signing; both need the App Group `group.com.riangle.nimbra` and the Keychain group `$(AppIdentifierPrefix)com.riangle.nimbra`, and the app the Push Notifications capability (`aps-environment`, development; an App Store export makes it production).

- **Microsoft** accounts are pushed as an alert the extension fills in with the message (`PushPeek.peekGraph`), with nothing to set up.
- **Gmail** accounts use Nimbra's Pub/Sub topic from `Config/Push.xcconfig` (`NIMBRA_GMAIL_TOPIC`, `projects/nimbra-515321/topics/gmail-push`, committed: it is not a secret). Empty, Gmail stays on the background refresh. A Gmail push is silent: it wakes the app, which checks as the background refresh does.
- A sign-in made before Nimbra asked for push answers `needsConsent` and stays on the background refresh until it is signed in again.

The simulator gets a sandbox token on Apple silicon; a device build needs the provisioning profile Xcode makes for the capabilities above.

## Default mail app

iOS lists Nimbra under Settings › Apps › Default Apps › Email only with the managed entitlement [`com.apple.developer.mail-client`](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.mail-client). Apple grants it on request: the developer account's Account Holder fills in [this form](https://developer.apple.com/contact/request/default-mail-client). `Info.plist` already declares the `mailto` scheme Apple asks for.

Once it is granted, turn it on for the App ID `com.riangle.nimbra` and add it to `Nimbra/Nimbra.entitlements` as `true`. Not before: a device build can't be signed with an entitlement its provisioning profile doesn't have.

## Working on the engine

To build the app against your own copy of [nimbra-core](https://github.com/nimbra-mail/core) instead of the release, clone it next to this repo, build its XCFramework (this needs Rust, through rustup) and switch to it:

```sh
git clone https://github.com/nimbra-mail/core ../core
../core/scripts/build-ios-core.sh   # again after every change to the engine
scripts/local-core.sh on            # NimbraCore from ../core
scripts/local-core.sh status        # which one Nimbra.xcodeproj uses
scripts/local-core.sh off           # back to the release
```

`on` writes a gitignored `project.local.yml` that includes `project.yml` and replaces the NimbraCore package with `../core`, then generates the project from it; `project.yml` stays as it is. XcodeGen has no optional include, so while it is on, regenerate with `xcodegen --spec project.local.yml` (or run `on` again): a plain `xcodegen` goes back to the release. To take up a new engine release, change `exactVersion` in `project.yml` and run `xcodegen`.

## Tests

```sh
xcodebuild -project Nimbra.xcodeproj -scheme Nimbra \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

The tests (Swift Testing) are in `NimbraTests`: the app model on a fake engine (listing, paging, actions, offline and signed-out states, sign-in), IMAP setup, error mapping, the OAuth config, the Keychain store (in the simulator), MX records, and the engine's offline calls.

## Layout

- `project.yml`: the XcodeGen spec (target, iOS 26, Swift 6, build settings)
- `Nimbra/App/`: the app entry, the root view (Welcome or the tabs) and the tab bar
- `Nimbra/Features/`: one folder per screen (Welcome, Add account and IMAP setup, Inbox, Thread, Compose, Snooze, Mailboxes, Inbox zero, Search)
- `Nimbra/Engine/`: the engine's host (its threads, folders, DNS resolver, OAuth config and errors)
- `Nimbra/Background/`: notifications, the background refresh and push (the device, each account's registration, nothing shown twice)
- `NotificationService/`: the Notification Service Extension that fills in a Microsoft push's notification
- `NimbraWidgets/`: the Home Screen widgets (Unread, Accounts, Inbox)
- `Shared/`: what the app and the extensions share (the Keychain store, the push snapshot, the notification ledger and ids, a push's payload and words; in `Widgets/`, what the widgets show, their links and their buttons)
- `Nimbra/Model/`: the app state (`AppModel` and its areas), threads, messages, people, accounts, and the sample mail with its engine
- `Config/`: the build's xcconfig, push's Gmail topic (`Push.xcconfig`), and the OAuth client ids (`OAuth.xcconfig`, gitignored)
- `docs/architecture.md`: the layers, and where a feature plugs in (see [Architecture](architecture.md))
- `Nimbra/Design/`: text styles, icons, avatars, label pills, grouped cards and buttons
- `Nimbra/Resources/`: the asset catalog (colors, icons), fonts, the app icon (`AppIcon.icon`, the same Icon Composer file as the Mac app) and the string catalog
- `NimbraTests/`: unit tests
