# Byheart

An iPhone app for saving, tagging and quickly finding quotes from books, talks and articles. One person, no accounts, no network beyond iCloud, a daily look for new quotes and, for some languages, Apple's speech recognition.

Requires iOS 18 or later. For a native preview without installing Xcode, use [TestFlight with GitHub Actions](TESTFLIGHT.md). The first internal build stores quotes locally and supports sharing from Safari.

## Themes

Open Settings, then Theme. Choose Cinder, Saltwater, Firefly, Fresco, Nocturne, Glasshouse, Velvet, Solstice, Undertow or Daydream to apply it immediately. System follows your iPhone’s appearance and is the default. The app, its widget and the share extension remember the choice on this device. Changing it leaves quotes and tag colours alone.

## Settings and safekeeping

The gear in the library toolbar opens Settings: theme, quote of the day, export and import, Recently Deleted, help and the version.

- **Search** looks in the words, author, source, page, note and tags of every quote. When it finds a quote by its page or its note, the list shows that part.
- **Quote of the day** shows at the top of the library and, if you turn it on, as a daily notification. It comes from Byheart's own collection, from your library, or from both in turn. Every quote gets a turn before any repeats. The next 30 are always waiting, so opening the app once a month keeps the notifications coming.
- **Widgets** show the quote of the day on the Home Screen in three sizes, and on the Lock Screen above or below the clock, in the colours of your theme. Tap one to open its quote. Settings, then Widgets shows how to add them.
- **New quotes** have two buttons on the card: one shows another, the other adds the quote to your library with its topics as tags. In your library, the card has a star for your favorites instead. Pick the topics you like in Settings.
- **Voice:** tap the button in the quote box and say the quote. The dots follow your voice. Speech becomes text on the iPhone when iOS supports that for your language, and otherwise on Apple's servers. No recording is kept. The share sheet has no voice button, because iOS gives extensions no microphone.
- **Notes** say why a quote matters to you. You can write one when you save from another app, too. They stay in your library, and never show in a picture or text you share, the daily notification or the widget. A JSON export has them, because it is there to bring everything back. A Markdown export has them only if you turn that on.
- **Unfinished quotes** stay when you leave the app in the middle of one, also when you were editing. Open the form again to go on or to start fresh. What you left in the share sheet of another app waits at the top of the library.
- **Recently Deleted** keeps a deleted quote for 30 days. Exports leave these out, and importing a file puts back any that are in it.
- **Export and import:** a JSON file holds every quote, and Byheart can import it again. An import only adds what is missing and leaves your quotes as they are. When the file knows more about a quote than your library does, you see what, and one button fills in what is empty.
- **Backup reminder:** builds without iCloud suggest an export once there are five quotes, and again after 30 days if anything in your library has changed since. Saving the file or sending it somewhere counts. Copying it does not, because the next thing you copy replaces it.
- **Share** turns a quote into a picture in the colours of your theme and with its ribbon, square for messages and posts or tall for stories, or sends it as text. The size of the words follows the length of the quote, and its last line is in italics.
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
- `Byheart` is the app, `ByheartShare` the share extension and `ByheartWidget` the widget.

Seven things worth knowing before changing anything:

- **Only the app syncs.** The extension writes to the shared store and the app uploads it, either when opened or in a background refresh that iOS schedules. Two processes syncing one store conflict with each other ([TN3164](https://developer.apple.com/documentation/technotes/tn3164-debugging-the-synchronization-of-nspersistentcloudkitcontainer)).
- **Tags can arrive twice.** CloudKit allows no unique constraints, so two offline phones can both create the same tag. `Library.mergeRepeatedTags` folds them together.
- **The widget never opens the library.** iOS stops an extension that still holds a shared database when it goes to sleep. The app leaves the coming 30 quotes in the shared settings instead (`DailyPages`) and asks iOS to draw the widget again when they or the theme change.
- **Every kind of notification keeps to its own.** iOS has one queue for the whole app, with room for 64. `NotificationSchedule` replaces the notifications of one kind, known by how their identifiers start, and never touches the rest.
- **No change fails quietly.** `Library` makes sure there is room before it changes anything, because iOS cannot open the store again after a save that fails on a full disk. When a save is turned down for another reason, it puts everything back. Screens make their changes through `Problem.attempt`, which says what did not work and offers the same change again. Launch with `-demo -demo-refusing` to see it. When the library itself does not open, `ByheartStore` looks for the same room, because SwiftData gives no reason. Launch with `-demo -demo-full` to see that.
- **Half a quote is never in the library.** `DraftStore` keeps what is typed in files next to it, one for each form, half a second after the last letter and whenever the form leaves the screen. So nothing unfinished is listed, found or exported, and the app can finish what was left in the share extension. A new quote gets its `id` when its form opens, which shows later whether it was saved after all. Launch with `-demo -demo-unfinished` to see what was left in every form.
- **Tag membership is read from `Quote.tags`,** never from `Tag.quotes`, which can lag after the extension saves.

## The collection of new quotes

`ByheartKit/Sources/ByheartKit/Resources/quotes.json` ships with the app. While new quotes are on, the app also looks once a day for a newer version of that file on `main`, so quotes can be added without a new build. The request says nothing about the reader. To change the collection:

1. Edit `quotes.json`. Take quotes from books on [Project Gutenberg](https://www.gutenberg.org) that are out of copyright in the United States, and put the number of the book in `book`. Give a new quote a new `id` (`uuidgen` makes one) and never change an old one, because it links the quote to people's libraries.
2. Run `python3 Tools/check_quotes.py`. It compares every quote with its book word for word.
3. Raise `version` by one. Phones ignore the file otherwise.
4. Merge into `main` once the tests pass.

Leave `format` alone. Raise it only for a change that older versions of the app cannot read, because they then stay with the quotes they have.

## Export format

JSON holds every quote and tag except what is in Recently Deleted, and is safe to import twice: quotes are matched by `id`, then by wording, and nothing that is already saved changes. `Backup.plan` decides what an import does, and `Difference` has what the file says about a saved quote that the library does not. "Add missing details" fills empty fields and adds tags. It never replaces a word, and a favorite stays what it is on this phone. Only `text` is required, so a file written by hand works too:

```json
{ "quotes": [{ "text": "Simplify, simplify.", "author": "Thoreau", "tags": ["simplicity"], "favorite": true }] }
```

Stay at `version` 1 and add optional keys, because older builds ignore keys they do not know. Raise it only if an older build would do damage with the file. Markdown is for reading elsewhere and cannot be imported.

## Tests

Product, Test in Xcode runs everything. The TestFlight workflow checks the device archive and runs the unit tests on a simulator. Test saving from Safari on the installed build. iCloud sync needs two signed in devices, so check that by hand.
