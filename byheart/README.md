# Byheart

An iPhone app for saving, tagging and quickly finding quotes from books, talks and articles. One person, no accounts, no network beyond iCloud and, for some languages, Apple's speech recognition.

Requires iOS 18 or later. For a native preview without installing Xcode, use [TestFlight with GitHub Actions](TESTFLIGHT.md). The first internal build stores quotes locally and supports sharing from Safari.

## Themes

Open Settings, then Theme. Choose Ember, Tide, Moss, Clay, Dusk, Fern, Cherry, Saffron, Abyss or Bloom to apply it immediately. System follows your iPhone’s appearance and is the default. The app and share extension remember the choice on this device. Changing it leaves quotes and tag colours alone.

## Settings and safekeeping

The gear in the library toolbar opens Settings: theme, quote of the day, export and import, Recently Deleted, help and the version.

- **Quote of the day** gives every quote a turn before any repeats. It shows at the top of the library and, if you turn it on, as a daily notification. The star on the card adds it to your favorites. The next 30 are always waiting, so opening the app once a month keeps them coming.
- **Voice:** tap the button in the quote box and say the quote. The dots follow your voice. Speech becomes text on the iPhone when iOS supports that for your language, and otherwise on Apple's servers. No recording is kept. The share sheet has no voice button, because iOS gives extensions no microphone.
- **Recently Deleted** keeps a deleted quote for 30 days. Exports leave these out, and importing a file puts back any that are in it.
- **Backup reminder:** builds without iCloud suggest an export once there are five quotes, and again after 30 days if anything new was added.
- Press and hold a quote to copy, share, favorite, edit or delete it from the list.

## Run locally with Xcode 26 or later

1. Create `Local.xcconfig` next to this file with your team: `DEVELOPMENT_TEAM = ABCDE12345`. Git ignores it.
2. Open `Byheart.xcodeproj` and run on your iPhone. Automatic signing registers the App Group and iCloud container.
3. In Safari, tap Share, scroll to the end of the app row, tap More and turn Byheart on.

iCloud needs a paid Apple Developer account. To use other identifiers, change `BYHEART_ID` in `Config.xcconfig`. Everything else follows from it.

**Before enabling iCloud in TestFlight or the App Store,** run the app once from Xcode while signed in to iCloud, add a quote with a tag, then open the [CloudKit Console](https://icloud.developer.apple.com) and deploy the schema to production. Until then, builds from TestFlight cannot sync.

## How it fits together

- `ByheartKit/Sources/ByheartCore` is plain Swift: search and highlighting, label colours, duplicate matching, backup files, and reading what Books and Safari share.
- `ByheartKit/Sources/ByheartKit` has the SwiftData models, `Library` (every change goes through it), the shared theme palettes, and the quote form both targets show.
- `Byheart` is the app. `ByheartShare` is the share extension.

Three things worth knowing before changing anything:

- **Only the app syncs.** The extension writes to the shared store and the app uploads it, either when opened or in a background refresh that iOS schedules. Two processes syncing one store conflict with each other ([TN3164](https://developer.apple.com/documentation/technotes/tn3164-debugging-the-synchronization-of-nspersistentcloudkitcontainer)).
- **Tags can arrive twice.** CloudKit allows no unique constraints, so two offline phones can both create the same tag. `Library.mergeRepeatedTags` folds them together.
- **Tag membership is read from `Quote.tags`,** never from `Tag.quotes`, which can lag after the extension saves.

## Export format

JSON holds every quote and tag and is safe to import twice: quotes are matched by `id`, then by wording, and anything already saved is skipped. Only `text` is required, so a file written by hand works too:

```json
{ "quotes": [{ "text": "Simplify, simplify.", "author": "Thoreau", "tags": ["simplicity"], "favorite": true }] }
```

Markdown is for reading elsewhere and cannot be imported.

## Tests

Product, Test in Xcode runs everything. The TestFlight workflow checks the device archive and runs the unit tests on a simulator. Test saving from Safari on the installed build. iCloud sync needs two signed in devices, so check that by hand.
