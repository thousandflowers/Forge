<div align="center">

<img src="docs/icon.png" alt="Forge" width="148">

# Forge

**Rename a file, and it becomes what you called it.**<br>
A free, open source file converter for macOS.

[Download](https://github.com/thousandflowers/Forge/releases/latest) · [First launch](#first-launch) · [What it does](#what-it-does-to-a-file) · [Command line](#command-line) · [Next to the others](#next-to-permute-clop-and-handbrake) · [Build it](#build-it-yourself)

[![Build and Test](https://github.com/thousandflowers/Forge/actions/workflows/build.yml/badge.svg)](https://github.com/thousandflowers/Forge/actions/workflows/build.yml)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-blue.svg)](https://developer.apple.com/macos)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

</div>

<p align="center">
  <img src="docs/screens/rename.gif" alt="In the Finder, harbor.heic is renamed harbor_800px.heic, and a copy 800 pixels wide appears beside it: 100 KB where the original is 3.6 MB" width="820">
</p>

Photos, videos, recordings, documents, spreadsheets, 3D models, subtitles, fonts. Forge converts them on your Mac, with the frameworks macOS already has first. What those cannot do is done by tools you choose to download, each one checked against its fingerprint before it is used. Your files never leave your Mac.

> Alpha. It works, it is tested, and it is still changing week to week.

## First launch

Forge is not notarized by Apple yet, so macOS stops it the first time. You do this once:

- **macOS 15 or later:** open Forge, close the warning, then go to System Settings, Privacy & Security, and press **Open Anyway**.
- **macOS 13 and 14:** right-click Forge in Applications and choose **Open**.
- **Or in Terminal:** `xattr -dr com.apple.quarantine /Applications/Forge.app`

The disk image has a file called **Open Me First** with the same steps.

## Say it in the name

Choose a folder to watch, and rename a file in it:

| You rename it | You get |
| --- | --- |
| `Letter.md` → `Letter.pdf` | A PDF |
| `clip.mov` → `clip.gif` | An animated GIF |
| `holiday.jpg` → `holiday_max2MB.jpg` | The same photo, under 2 MB, at the best quality that fits; only where quality is not enough does it get fewer pixels. `_max500KB` works too, and so does `_2MB` without the `max`, in capitals or not |
| `holiday.jpg` → `holiday_800px_privacy.jpg` | 800 pixels wide, without the place, the date, the camera's name and serial numbers, or yours. [What it takes out and what it leaves](#what-leaves-with-your-files) |
| `sheet.jpg` → `sheet_scan.jpg` | The sheet in the photo, straightened and lit |
| `shot.png` → `shot_1x.png` | A Retina screenshot at half its pixels: 2400 wide becomes 1200, marked 72 DPI |
| `shot.png` → `shot_srgb.png` | The same picture in sRGB, the colors every browser and phone shows the same |
| `photo.jpg` → `photo_half.jpg` | Half as wide and half as tall. `_25pct`, or any other percentage, works the same way, on videos too |
| `talk.m4a` → `talk.txt` | What is said in it |
| `anything_ask.jpg` | A small menu beside the pointer asks what you want |
| `anything_help.jpg` | The words there are for that kind of file, beside the pointer. The file gets its name back |

`_1x` and `_2x` read the picture's DPI, so they are for screenshots: 144 DPI is a 2x picture, 216 a 3x one. A picture for print (300 DPI), or one that does not say its DPI, is left as it is, and the card says to use `_50pct` instead. Whenever a screenshot is made smaller, by a word or by a width, it comes out marked 72 DPI, or 144 after `_2x`, so it opens at the size it has. A picture for print keeps its DPI.

`_srgb` converts the colors, pixel by pixel, and writes the sRGB profile into the file: it does not put a new label on the old numbers. It is for a wide-gamut picture (Display P3, as an iPhone photo or a Mac screenshot is) on its way to a place that throws the profile away or never reads it, where it would come out dull. Colors sRGB cannot show become the nearest it can. Sixteen bits a channel stay sixteen, and a picture that is sRGB already keeps the numbers it had. It adds up with the other words (`screenshot_srgb_privacy.png`) and is for pictures: on a video or a PDF the card says so and the other words are still done. Without it a picture keeps the color space it came in. The Store's `_igpost`, `_story` and `_email` now end in sRGB; one you installed before stays as you have it until you install it again.

Under the folder's **Converts**, tick **Renamed files** and every other file in the folder is left alone, so a whole Desktop can be watched. Your own presets can have a word too: give one the word `web`, and `photo_web.jpg` runs it.

What you add to a file's name in a rename is read word by word, and the card says what became of each (a file given another name altogether is read from the end, as one that arrives is): `holiday_800px_1080p_foo.jpg` is made 800 pixels wide, and the card has a row for each word: `_800px` ticked, `_1080p` only for videos, `_foo` not a word Forge knows. If none of what you typed is a word, nothing is converted, and the card says why. A word one letter from a real one is asked about on the card (`_gary` is not a word Forge knows. Did you mean `_gray`?) and nothing is done until you answer; a long one that could only be one thing, like `_privcy`, is put right in the name and said. History keeps the same lines.

Words begin with an underscore. If you would rather another sign, choose it in Settings, under Automatic: with `@`, the name is `photo@800px.jpg`, and an underscore is part of the name like any other character. One sign at a time, and not a letter, a number, a space, a dot, a slash or a colon.

A card in the corner of the screen says what was made, and has an Undo button. While the card is up, ⌘Z does the same, in the Finder too: what was made goes to the Trash and the original is as it was. Press it again for the conversion before that one. In Forge's own window ⌘Z works after the card has gone, for everything converted on its own since Forge was opened. Click the card to see it in History.

`_ask` asks in any watched folder, and so do the words that ask one thing: `_asksize`, `_askwidth`, `_askquality` and `_askformat`. Several files of one kind that ask together are asked about once. Hold the pointer over an answer in the menu and it says what that answer is called in a name, for the next time.

`_help` shows the words for that kind of file, and gives the file the name it had. Click a word in the list and it is done to that file, with the same card and the same Undo. A word with a number in it, like `_800px`, is copied instead, to be typed with your own number. The same list is in the menu bar, under Words, for every kind of file. There a click does the word to the file selected in the Finder. The first time, macOS asks whether Forge may ask the Finder which file that is. Say no, or select nothing, and the word is copied.

A file kept in iCloud that is not on this Mac yet is asked for and left as it is, name and all, until it is here. With a connection that is a few seconds. If it takes longer, a card says Forge is waiting for iCloud, or what iCloud said went wrong, and the file is converted when it has come. From the command line `forge convert` waits a minute and then says it could not download the file; `forge watch` waits as the app does.

A folder's name works the same way, for every file inside it. Drop `delivery_800px_privacy` on the window, the Dock icon or a preset, and Forge first says what it will do (`32 images → _800px + _privacy · 3 data files copied unchanged`), then writes everything into `delivery (Forge)` beside it, laid out the same, with the words taken out of the folder names. The original is never touched.

- Words add up along the way: a photo in `delivery_privacy/rossi_800px/` gets both.
- When two say different things, the one nearer the file wins: `photo_q60.jpg` in `clients_q80/` comes out at 60.
- Each file takes only what it can do. A PDF in a folder `_mute` is copied as it is, and so is anything Forge does not open.
- Hidden files and links are left out, and an app or a photo library is copied whole.

It does not have to be dropped. In a watched folder, rename a folder inside it to `delivery_800px_privacy` and the same happens on its own, as it does for a file renamed there.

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

## Or any other way you like

- **Drop it** on the window, on the Dock icon, or on the drop zone that the menu bar icon opens.
- **Drag it with a key held down**, and a menu opens over the file with what it can become. It comes out of the notch too, on a Mac that has one.
- **Right-click it** in the Finder, under Services.
- **Let a folder do it.** Whatever lands in a watched folder is converted as it arrives.
- **Call it** from Shortcuts, from the command line, or from an assistant.

Dragging, dropping on the notch and the conversions nobody asks for are off until you turn them on in Settings. One thing is on from the start: on a Mac with a notch, a conversion shows its progress there. Settings moves that to the menu bar, or turns it off.

**Forge can live in the menu bar alone.** Settings › General › Hide the Dock icon takes it out of the Dock and out of ⌘Tab at once, without quitting, and puts it back the same way. The hammer in the menu bar still opens the window, History and Settings. Started with the icon hidden, Forge opens no window: it is in the menu bar, watching its folders and hearing renames as always, and the window comes when the hammer is asked for it (on macOS 13 and 14 the window still opens at launch). With the icon hidden there is nothing in the Dock to drop on, and Forge has no menus at the top of the screen. If the hammer is out of reach behind the notch of a full menu bar, open Forge again from the Finder or Spotlight: its window comes, and the icon stays hidden. macOS shows the icon for an instant while Forge starts.

## The window

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screens/convert-dark.png">
  <img src="docs/screens/convert-light.png" alt="A picture dropped on Forge, with the formats it can become and what can be done to it" width="820">
</picture>

Drop some files, and Forge asks what they should become: a photo is asked about its size and quality, a video about its codec, a recording about its words. A file is offered only what it can become on this Mac, and a control that would be ignored is not shown. Files of different kinds go through a preset together.

**A size is a promise, not a setting.** Ask for 2 MB and Forge writes the file, measures it, and writes it again until it fits, giving up quality first and pixels only after that. If it cannot get there, it says so.

## What it does to a file

Fifty things, each one a block in a preset, a word in a name, and `--do` on the command line.

| | |
| --- | --- |
| **Pictures** | `_nobg` `_scan` `_enhance` `_upscale2x` `_half` `_1x` `_crop1x1` `_rotate90` `_brightness+10` `_blurbg` `_gray` `_srgb` `_round40` `_border40` `_mark(©)` `_grid3x3` `_layers` `_nogps` `_gps10km` `_roughgps` `_noserial` `_nocamera` `_nodate` `_noauthor` |
| **Videos** | `_trim10-45` `_crop16x9` `_speed2x` `_slowmo2x` `_mute` `_reverse` `_loop3` `_1080p` `_fps30` `_frames5s` `_at12s` `_splitchapters` `_sync+200ms` |
| **Sound** | `_voice` `_normalize` `_nosilence` `_fade3s` `_pitch+2` `_mono` `_wave` |
| **PDF** | `_lighter` `_pages2-5` `_nopages1` `_splitpages` `_2up` `_numbers` `_tables` `_images` `_dpi300` `_askpassword` `_unlock` |
| **The rest** | `_min` and `_pretty` for JSON, XML, CSS and JavaScript, `_sha256` and `_base64` for anything |

Words add up: `clip_trim10-45_mute_720p.mp4` does all three. Some need a tool that macOS does not come with, and Forge says which one.

## Presets

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screens/presets-dark.png">
  <img src="docs/screens/presets-light.png" alt="The Presets screen" width="820">
</picture>

A preset is a chain of blocks, drawn the way Shortcuts draws one. It can ask a question each time it runs, write several formats at once, take different ways for different files with **If**, and split into copies that are joined again later, or merged into one PDF.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screens/editor-dark.png">
  <img src="docs/screens/editor-light.png" alt="A preset that splits a photo into a copy for the web and one for the archive" width="820">
</picture>

A preset is data, not code: a name and a list of things Forge already knows how to do. Installing somebody else's cannot make the app do anything new.

## The Store

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screens/store-dark.png">
  <img src="docs/screens/store-light.png" alt="The Store, with presets to install" width="820">
</picture>

Ready-made presets, one for each thing Forge does, and a shelf of starter presets kept in this repository. Anybody can add one with a pull request; so far they are all Forge's own.

**Tools** lists what your Mac can do, read from your Mac at that moment, and what is missing. Nothing else has to be installed for the core to work. For the rest (ffmpeg, pandoc, WebP, LibreOffice, calibre, DuckDB, Blender, Typst), press Download: Forge fetches the build it was tried with from whoever makes it (for ffmpeg, the build the Jellyfin project makes; [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) has every address), checks its fingerprint before using it, and keeps it in its own folder. No Homebrew, no password. Nothing is fetched until you press.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screens/tools-dark.png">
  <img src="docs/screens/tools-light.png" alt="The Tools shelf of the Store, with what can be added to this Mac" width="820">
</picture>

## Careful with your files

- A conversion is written to one side and moved into place when it is whole.
- Two files heading for the same name both arrive.
- Replacing originals asks first, and keeps a backup unless you turn that off.
- A file that would come out heavier is not handed over as a lighter one.
- Every conversion is in **History**, where it can be undone, run again or saved as a preset.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screens/history-dark.png">
  <img src="docs/screens/history-light.png" alt="The History screen" width="820">
</picture>

## What leaves with your files

A photograph carries where it was taken, and a PDF carries who wrote it. Forge can keep everything, remove the place, or remove whatever identifies a person, a device or a moment: in Settings, in a preset, for one batch, or with `_privacy` in a name.

`_privacy` is all of it at once. Five words take one thing each from a picture, and leave the rest:

- `_nogps`: the GPS position, with its altitude and its clock. The name of the city, where one is written, stays.
- `_gps10km`: the GPS position to within 10 kilometers, so that it says the town and not the door. Any number from 1 to 1000 works, and `_roughgps` is `_gps10km` for whoever does not want to choose one. The position is moved to the nearest corner of a grid, the same corner for every photo taken there, and the altitude and the direction are taken out. No map is looked up, so nothing goes over the network.
- `_noserial`: the serial numbers of the camera and of the lens.
- `_nocamera`: what the camera and the lens are called: the make, the model, the lens's name, the name a phone writes as its computer, and the notes the maker keeps under its own name. The serial numbers stay, and so does how the picture was exposed: the aperture, the focal length, the software's version.
- `_nodate`: the date and time it was taken, digitized and last changed, as EXIF, TIFF, GPS, IPTC and a PNG's own text write them. The clock's distance from UTC stays, as it does with `_privacy`.
- `_noauthor`: author, owner, credit, source and copyright.

Like `_privacy`, each takes the tags on its list, and a camera maker's own notes can say the same thing under a name no list has. A serial number, an owner and a camera's model are found by what the tag is called, wherever it is.

They add up: `holiday_800px_nogps_noserial.jpg` is 800 pixels wide, with no place and no serial numbers, and still has its date, so Photos puts it where it belongs.

`_privacy` takes out of a picture:

- **The place:** the GPS coordinates, altitude and GPS time, and the city, region and country written beside them.
- **The moment:** the date and time it was taken, digitized and last changed.
- **The device:** the make and model of the camera and of the lens, both serial numbers, the software, the name of the computer, and the notes a camera maker writes for itself.
- **The person:** author, owner, copyright, caption, title, comments, keywords and credits, whether they are written as EXIF, IPTC, XMP or a PNG's own text.

It leaves:

- **How the picture was exposed:** shutter speed, aperture, ISO, brightness, focal length and zoom.
- **The range of the lens** (`LensInfo`, for example 2.22-9mm f/1.78-2.8), which can say what kind of camera it was.
- **The clock's distance from UTC** (`OffsetTime`, for example +01:00), which says the time zone and not the time.
- The color profile, the orientation, the resolution and the size in pixels, because without them the picture comes out wrong.

A tag is taken out because it is on Forge's list, so one that no list names is carried across. If a picture has to say nothing at all, look at the copy with `exiftool` before you send it.

From a PDF it takes the author, the subject, the keywords, the program that made it and the XMP packet, and keeps the title. The copy then names the version of macOS that rewrote it, and the moment it did. From a film or a recording it keeps at most the title, the artist, the album, the artwork and the track number, and takes the rest: the place, the camera, the dates, the comments and the copyright. A memo whose artist is your name still says so, and the copy is dated when Forge made it.

Forge can also suggest faces and names to cover up. It misses things, so every box starts unticked and nothing is covered until you say so. It is help, not anonymization.

## What goes over the network

Two things, and neither is a file of yours:

- Opening the **Store** fetches the list of presets from this repository on GitHub.
- Pressing **Download** on a tool fetches that tool from whoever makes it, or for ffmpeg from the Jellyfin project, which builds it for the Mac.

That is all. There is no account, no analytics, no crash reporting and no update check.

A file of yours kept in iCloud and not on this Mac yet is downloaded by macOS, from your own iCloud, when you ask Forge to convert it. It is the download the Finder does when you open the file, and Forge sends nothing.

A recording is turned into text only in a language whose model is on your Mac. A language that would have to go to Apple's servers is refused, and Forge says where to add it: System Settings, Keyboard, Dictation. The tools Forge runs (ffmpeg, pandoc, LibreOffice and the rest) are run with no access to the network, so a document that names a picture on somebody's server is converted without asking that server for it.

## Install

Take the `.dmg` from [Releases](https://github.com/thousandflowers/Forge/releases/latest), open it, and drag Forge to Applications. It runs on Apple silicon and Intel, on macOS 13 Ventura or later.

Or with Homebrew, which also puts `forge` on your path:

```bash
brew install --cask thousandflowers/tap/forge
```

It is not notarized, so macOS stops the first launch: [what to do, once](#first-launch).

## Command line

The app is also `forge`:

```bash
ln -s /Applications/Forge.app/Contents/MacOS/Forge /usr/local/bin/forge
```

```bash
forge convert *.png --to jpeg --quality 80 --out ./web
forge convert clip.mov --do trim10-45 --do mute --out ./out
forge convert shot.png --do 1x --out ./out
forge convert *.jpg --resize 50% --out ./small
forge convert photo.heic --preset "Web JPEG" --out ~/Desktop
forge join one.pdf two.pdf --out ./out
forge watch ~/Desktop --preset "Web JPEG" --out ~/Desktop --only-renamed
forge watch ~/Pictures/in --to jpeg --out ~/Pictures/web --subfolders named
forge formats
```

Without `--out`, what `forge convert` and `forge join` make lands beside the original, under a name that is free. `forge watch` has to be told: `--out`, or `--overwrite` to convert in place. `--subfolders none`, `named` or `all` says which subfolders it hears, as in the app; `--recursive` is `all`. With `--only-renamed`, a file put into a named subfolder is converted as it lands under `--subfolders named`, and has to be renamed under `all`, as it always had. `forge` uses the presets you made in the app, writes to the same History, and exits non-zero if a file failed. Converted paths go to stdout, problems to stderr.

`forge mcp` lets an assistant convert, over the Model Context Protocol. It works on copies: an original is never replaced from there.

## Next to Permute, Clop and HandBrake

Three Mac apps people reach for to do part of this, and what is different about each. All three are older than Forge and more finished.

| | Forge | [Permute 4](https://software.charliemonroe.net/permute/) | [Clop](https://lowtechguys.com/clop/) | [HandBrake](https://handbrake.fr) |
| --- | --- | --- | --- | --- |
| What it is for | Turning a file into another, of almost any kind | Converting video, audio and pictures | Making pictures, videos and PDFs smaller, by itself | Transcoding video, with every setting in reach |
| Kinds of file | Pictures, video, sound, PDF, documents, spreadsheets, data, 3D models, subtitles, fonts | Video, audio, pictures | Pictures, video, PDF | Video |
| How you ask | The file's name, a drop, a watched folder, Shortcuts, the command line | Drop it on the window, with presets | It watches the clipboard and folders; a drop zone; Shortcuts | A window with presets and a queue; a command line |
| Price | Free | $14.99, once | Free for the basics, €15 once for the rest | Free |
| Source | Open, MIT | Closed | Open, GPL 3 | Open, GPL 2 |
| Runs on | macOS 13 or later, Apple silicon and Intel | macOS 26 or later, Apple silicon (Permute 3 for older Macs) | macOS 13 or later | macOS, Windows and Linux |
| How long it has been around | Since 2026. Alpha | Years, four major versions | Years | Many years; version 1.11 |

Where the others are better, plainly:

- **Only video, and you care how it is encoded:** HandBrake has more settings for that than anything here, and years of people testing them.
- **Video, audio and pictures, with no thought:** Permute is the smoother tool today.
- **Smaller screenshots and clips without asking:** that is Clop.
- **Forge** is for when the file could be anything, and you would rather say what you want in its name. It is the youngest of the four, and it is not notarized yet, so macOS stops its first launch ([what to do, once](#first-launch)).

Prices and requirements as their makers stated them in December 2026.

## Build it yourself

```bash
git clone https://github.com/thousandflowers/Forge.git
cd Forge
./Scripts/build_app.sh      # makes build/Forge.app
open build/Forge.app
```

`swift build` alone makes an executable without a bundle, and macOS shows no window for it. `swift test` runs everything, in a folder of its own, and never touches your data.

<details>
<summary>How it fits together</summary>

```
SwiftUI  ──▶  ProcessingCoordinator  ──▶  one processor for each kind of file
                     │                     (Core Image, AVFoundation, PDFKit, Vision, ModelIO)
              names and places             MonitoredFolderWatcher (FSEvents)
              write aside, then move       PersistenceManager (JSON in Application Support)
```

- **FormatCatalog** asks the Mac what it can read and write.
- **ConvertKind** decides what a file is worth being asked.
- **ProcessingCoordinator** picks the processor, runs the chain, and names the result.
- **Toolbox** fetches a tool when you ask for it.

</details>

## Not here yet

- Notarization. The release pipeline is ready for it ([how](docs/NOTARIZATION.md)); what is missing is the Developer ID.
- Translating subtitles. Doing it offline needs more than macOS 13 has, and Forge will not send your files to a server to do it.

[The roadmap](docs/ROADMAP.md) has the longer list, with what Forge will not do and why.

## Contributing

Fork, branch, keep `swift test` green, open a pull request.

Something broke, or something is missing? [Open an issue](https://github.com/thousandflowers/Forge/issues/new/choose): there is a form for each. What changed in each release is in the [changelog](CHANGELOG.md).

MIT. See [LICENSE](LICENSE). What is somebody else's, in the app and among the tools it can fetch, is in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
