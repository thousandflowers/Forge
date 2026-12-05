# Every word

What the [README](../README.md#say-it-in-the-name) leaves out: how each word behaves, how a watched folder decides what to convert, and what happens to a folder given words.

## Pixels and color

`_1x` and `_2x` read the picture's DPI, so they are for screenshots: 144 DPI is a 2x picture, 216 a 3x one. A picture for print (300 DPI), or one that does not say its DPI, is left as it is, and the card says to use `_50pct` instead. Whenever a screenshot is made smaller, by a word or by a width, it comes out marked 72 DPI, or 144 after `_2x`, so it opens at the size it has. A picture for print keeps its DPI.

`_srgb` converts the colors, pixel by pixel, and writes the sRGB profile into the file: it does not put a new label on the old numbers. It is for a wide-gamut picture (Display P3, as an iPhone photo or a Mac screenshot is) on its way to a place that throws the profile away or never reads it, where it would come out dull. Colors sRGB cannot show become the nearest it can. Sixteen bits a channel stay sixteen, and a picture that is sRGB already keeps the numbers it had. It adds up with the other words (`screenshot_srgb_privacy.png`) and is for pictures: on a video or a PDF the card says so and the other words are still done. Without it a picture keeps the color space it came in. The Store's `_igpost`, `_story` and `_email` now end in sRGB; one you installed before stays as you have it until you install it again.

## How a name is read

Under the folder's **Converts**, tick **Renamed files** and every other file in the folder is left alone, so a whole Desktop can be watched. Your own presets can have a word too: give one the word `web`, and `photo_web.jpg` runs it.

What you add to a file's name in a rename is read word by word, and the card says what became of each (a file given another name altogether is read from the end, as one that arrives is): `holiday_800px_1080p_foo.jpg` is made 800 pixels wide, and the card has a row for each word: `_800px` ticked, `_1080p` only for videos, `_foo` not a word Forge knows. If none of what you typed is a word, nothing is converted, and the card says why. A word one letter from a real one is asked about on the card (`_gary` is not a word Forge knows. Did you mean `_gray`?) and nothing is done until you answer; a long one that could only be one thing, like `_privcy`, is put right in the name and said. History keeps the same lines.

Words begin with an underscore. If you would rather another sign, choose it in Settings, under Automatic: with `@`, the name is `photo@800px.jpg`, and an underscore is part of the name like any other character. One sign at a time, and not a letter, a number, a space, a dot, a slash or a colon.

## Undo

A card in the corner of the screen says what was made, and has an Undo button. While the card is up, ⌘Z does the same, in the Finder too: what was made goes to the Trash and the original is as it was. Press it again for the conversion before that one. In Forge's own window ⌘Z works after the card has gone, for everything converted on its own since Forge was opened. Click the card to see it in History.

## Asking and help

`_ask` asks in any watched folder, and so do the words that ask one thing: `_asksize`, `_askwidth`, `_askquality` and `_askformat`. Several files of one kind that ask together are asked about once. Hold the pointer over an answer in the menu and it says what that answer is called in a name, for the next time.

`_help` shows the words for that kind of file, and gives the file the name it had. Click a word in the list and it is done to that file, with the same card and the same Undo. A word with a number in it, like `_800px`, is copied instead, to be typed with your own number. The same list is in the menu bar, under Words, for every kind of file. There a click does the word to the file selected in the Finder. The first time, macOS asks whether Forge may ask the Finder which file that is. Say no, or select nothing, and the word is copied.

## iCloud

A file kept in iCloud that is not on this Mac yet is asked for and left as it is, name and all, until it is here. With a connection that is a few seconds. If it takes longer, a card says Forge is waiting for iCloud, or what iCloud said went wrong, and the file is converted when it has come. From the command line `forge convert` waits a minute and then says it could not download the file; `forge watch` waits as the app does.

## A folder given words

A folder's name works the same way, for every file inside it. Drop `delivery_800px_privacy` on the window, the Dock icon or a preset, and Forge first says what it will do (`32 images → _800px + _privacy · 3 data files copied unchanged`), then writes everything into `delivery (Forge)` beside it, laid out the same, with the words taken out of the folder names. The original is never touched.

- Words add up along the way: a photo in `delivery_privacy/rossi_800px/` gets both.
- When two say different things, the one nearer the file wins: `photo_q60.jpg` in `clients_q80/` comes out at 60.
- Each file takes only what it can do. A PDF in a folder `_mute` is copied as it is, and so is anything Forge does not open.
- Hidden files and links are left out, and an app or a photo library is copied whole.

It does not have to be dropped. In a watched folder, rename a folder inside it to `delivery_800px_privacy` and the same happens on its own, as it does for a file renamed there.

## Watched folders

**Which subfolders a watched folder hears.** None, to begin with: only what lands in the folder itself. Under Folders, each folder's menu has Subfolders, and it can be changed while the folder is watched, for the Desktop and Downloads like any other; what arrives from then on is heard the new way:

- **None.** Only the folder itself.
- **Named only.** Also a subfolder whose name says what it wants. A picture dropped into `Desktop/Trip_800px` is made 800 pixels wide; one dropped into `Desktop/Trip` is left alone. It is the subfolder directly inside the watched folder that has to be named, and what is deeper inside it comes with it.
- **All.** Every subfolder.

**When a watched folder converts a file.** The same menu has Converts. **Everything** converts whatever lands in the folder. Or the folder waits to be asked, and two things can ask, each with a tick of its own:

- **Renamed files.** A file whose name says what it wants.
- **Files put in a named subfolder.** A file put into a subfolder like `Trip_800px` is converted as it lands, the folder's name being the asking.

Both ticked is where the Desktop and Downloads begin. With only the first, a rename is wanted everywhere, in `Trip_800px` too. With only the second, a name starts nothing: a file renamed is left alone, a folder given words is not converted whole, and only what is put into a named subfolder is done (there, what the file's own name says is still added). It needs a subfolder to be watched: ticked alone where Subfolders is None, it puts Subfolders on Named only, and Subfolders put back on None ticks Renamed files too. The last tick taken off leaves Everything.

**One subfolder can say it for itself.** Two words are for a folder's name, in a watched folder, and win over the menu for that folder:

- **`_always`**: whatever lands in it is converted. `Trip_800px_always` goes on making pictures 800 pixels wide where the menu says Renamed files only.
- **`_once`**: what is in it when it is given its name is converted, and what lands in it afterwards is left alone until it is renamed. `Trip_800px_once` does that where the menu says a named subfolder asks.

In a file's name they are not words, and a folder dropped on Forge is converted once whatever the folders inside it are called.

On the Desktop and in Downloads the file is replaced where it is and the original kept in Backups, as for a file renamed there. A folder set up before keeps doing what it did: one that included its subfolders says All, and if it was only for renames it has Renamed files ticked, and Files put in a named subfolder too unless it watched all its subfolders.

From the command line, `forge convert delivery_800px_privacy --dry-run` says what would happen without writing anything.
