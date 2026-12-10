# Changelog

What changed in each release of Forge, newest first. The full history is in
the commits; this is what somebody using it would notice.

## Unreleased

## 0.4.0 - 2026-12-09

### Added

- **Forge updates itself.** The app looks in its releases on GitHub for a
  newer Forge, shows what it found and installs it when you say so: no disk
  image to download again. Forge › Check for Updates… looks now. The second
  time it is opened it asks whether it may look once a day by itself, and
  Settings › General has the same switch. An update is taken only if it is
  signed with Forge's key. The `forge` command never looks.
- **Do this to it, as round controls.** In the menu over a file, what can be
  done to it is a grid of round controls, four to a row, always in sight: it
  was a row of words under More.
- **The controls are yours.** Hold one for half a second, or right-click it,
  and they can be changed in place: the minus takes one away, dragging one
  onto another moves it, and Add a tool opens every tool for that kind of
  file, in groups, with a search and a tick on those already in the menu.
  Each kind of file keeps its own, and starts with eight.
- **Each its usual way.** Files of several kinds in the Convert window can
  go in one run, each made into what its kind most often becomes: *1 image →
  JPEG · 1 audio file → M4A · 1 document → PDF · 1 stays as it is*. A file
  already in that format is left as it is, and Convert counts only the rest.
  The menu brought up while dragging offers the same, one press, where it
  used to say only "Take one kind at a time".
- **Shake a file to open the drag menu.** Settings › Dragging › "Open the
  menu with": Shift (the keys chosen) or "Shaking the file", one or the
  other. A shake is three quick turns left and right, each stroke at least
  30 pt and mostly across; a slow, small, vertical or straight drag is not one.
- **Next to the file, when the file cannot be found.** With the Finder not
  in front, no Accessibility, or the file not on show, the card goes to the
  corner with its Undo, unless Settings › What you see says "Beside the
  pointer". With the Finder in front and the file found, it stays beside it.
- **Redo in History.** An undone row offers Redo under the pointer: what
  Undo sent to the Trash comes back to where it was, and an original that
  Undo put back from Backups is replaced again the way the conversion did
  it. Every file of a run comes back together, and the row lights up again.
  Where the Trash was emptied, or the row was undone before Forge noted
  where things went, Run again is offered instead; Run again is also in the
  row's menu.
- **The drag menu shows what a choice makes.** Under the file's name is
  what it is (*PNG · 851 kB · 1200 × 800*); with the pointer on a choice,
  what that choice would make of it, as History will say it: *becomes JPEG ·
  25 kB, 97% smaller*, *becomes a 1080 × 1080 JPEG, cut from the middle*,
  *becomes TIFF · 3.8 MB, bigger*, white where it changes. The picture
  shows it too: a crop dims what it cuts away, a resize sits smaller inside
  the original's size. Each choice says only what it changes, the weight or
  the size, and one heavier than the original says *↑ 3.8 MB*. The header
  changes at once from one choice to the next.
- **Subfolders: None, Named only, All.** Every watched folder says which of
  its subfolders it hears, in its menu under Folders, and it can be changed
  while the folder is watched, for the Desktop and Downloads too. Named only
  hears a subfolder whose name says what it wants: a picture dropped into
  `Desktop/Trip_800px` is made 800 pixels wide, and one in `Desktop/Trip` is
  left alone. A folder that included its subfolders says All; one that did
  not says None. From the command line, `forge watch --subfolders
  none|named|all`; `--recursive` still means all.
- **Converts: Everything, or two ticks.** Only when renamed, which was on
  or off, is now Converts in the folder's menu. Everything converts
  whatever arrives. Or the folder waits to be asked, by Renamed files, by
  Files put in a named subfolder, or by both: with the second, a file
  dropped into `Trip_800px` is converted as it lands. The second ticked
  alone needs a subfolder to be watched, so it puts Subfolders on Named
  only where it was None, and None chosen again ticks Renamed files too.
  Folders set up before keep doing what they did.
- **`_always` and `_once`, for one subfolder.** In a watched folder,
  `Trip_800px_always` converts whatever lands in it, and `Trip_800px_once`
  what was in it when it was called that and nothing after, whatever the
  folder's menu says for the rest.
- **Hide the Dock icon.** Settings › General. Forge leaves the Dock and ⌘Tab
  at once and stays in the menu bar, where the hammer opens the window,
  History and Settings as before; switched back, the icon returns, without
  quitting either way. Started with the icon hidden, Forge opens no window
  and goes on watching its folders from the menu bar (macOS 15 and later;
  before, the window still opens). macOS shows the icon for an instant at
  launch.
- **`_srgb`.** A picture's colors converted into sRGB, pixel by pixel, with
  the sRGB profile written into the file: a Display P3 photo or screenshot
  that looks the same in a browser that ignores profiles. It adds up with
  the other words (`screenshot_srgb_privacy.png`), keeps sixteen bits where
  there are sixteen, and is a block in the preset editor. For pictures. The
  Store's `_igpost`, `_story` and `_email` now include it; a copy installed
  before is not changed.
- **`_nocamera`.** A picture without what its camera and its lens are
  called: the make, the model, the lens's name and the maker's own notes.
  The serial numbers, the date and the place stay, each with a word of its
  own; `_privacy` takes all of it as before. From a name, a folder's name,
  `--do nocamera`, the MCP server, and as a block in the preset editor.
- **`_privacy` in four words.** `_nogps`, `_noserial`, `_nodate` and
  `_noauthor` each take one thing out of a picture and leave the rest, and
  they add up: `holiday_800px_nogps_noserial.jpg` has no place and no serial
  numbers and keeps its date. `_privacy` is still all of it at once. For
  pictures; a film or a PDF is left as it is and the card says so.
- **`_gps10km` and `_roughgps`.** The GPS position to within that many
  kilometers, from 1 to 1000: the photo still says the town and no longer
  the door. `_roughgps` is `_gps10km`. Every photo taken in one place is
  moved to the same point, and nothing is looked up on a map.
- **Files in iCloud that are not downloaded yet.** Forge now asks for the
  file and waits for it instead of opening it and hoping. Nothing is renamed
  or written meanwhile. If it takes more than ten seconds a card says
  "Waiting for iCloud. It will be converted when it is downloaded.", or what
  iCloud said went wrong, and the conversion happens when the file is here.
  `forge convert` gives up after a minute with "Could not download … from
  iCloud."; `forge watch` waits as the app does.
- **`_max500KB`.** A size in a name can be written with `max` in front:
  `_max500kb`, `_max2MB`, `_max1.5gb`, in capitals or not. It does what
  `_500KB` did and still does: lower the quality first, make the picture
  smaller only if that is not enough, and stop with a sentence where the size
  cannot be reached. The README, the list of words and the `_ask` menu show
  the spelling with `max`.
- **Finding the words.** `_help` on a file's name shows the words for that
  kind of file beside the pointer, and gives the file its name back. The same
  list is in the menu bar under Words, filtered by kind of file. A click does
  the word to the file that asked, or to the one selected in the Finder; a
  word with a number in it is copied, to be typed with your own. The `_ask`
  menu says what each answer is called in a name. The list, the parser and
  the README's table are held together by tests.
- **Words for scale.** `_half` and `_50pct` (any percentage from 1 to 400)
  make a picture or a video that share of its size. `_1x` and `_2x` read a
  screenshot's DPI and bring it to that density: a 2400 pixel Retina
  screenshot becomes 1200 wide with `_1x`. A picture for print, or one that
  does not say its DPI, is left as it is, and the card says to use `_50pct`.
  The same words work after `forge convert --do`, `--resize` takes `50%`, and
  the Resize block has a percentage beside pixels. (#68)
- **⌘Z undoes the last automatic conversion.** The same as the Undo button on
  the card in the corner: what was made goes to the Trash and the original is
  as it was. Press it again for the conversion before. It works in Forge's
  window and menu bar, and in the Finder for as long as a card is on screen.
  No permission is asked for it; in exchange, while a card is up the Finder
  does not hear its own ⌘Z. In any other app the key is never taken.
- A conversion asked for by a name in a watched folder now shows the card too.
- **The card says what each word in a name came to.** What you add to a
  file's name in a rename is read word by word, and the card has a row for each: the words
  Forge knows are done whatever stands between them and are ticked, a word
  for another kind of file is passed over with the reason beside it (`_1080p`
  only for videos), and so is one Forge does not know (`_foo` not a word
  Forge knows). History says the same (`_1080p skipped: only for videos`).
- **The sign that begins a word can be chosen.** An underscore, as it was,
  or another one from Settings, under Automatic: with `@` the name is
  `photo@800px.jpg`, in watched folders, in folders' own names, on the card
  and in `forge watch`. One sign at a time; an underscore is then part of the
  name.
- **A word with a slip in it is asked about.** `_gary` on a photo: the card
  asks whether `_gray` was meant, and waits. A word of six letters or more
  that could only be one thing (`_privcy`) is put right in the name without
  asking, and the card says `_privcy read as _privacy`.
- A card that is undone says **Undone** before it goes, and a click on a card
  opens it in History. History and the menu bar mark the row that ⌘Z would
  undo.

### Changed

- **More room in the sidebar.** Rows are 34 pt with 4 pt between them, the
  highlight and the icons sit further in, and the highlight has the app's
  own corners.
- **One look, one set of words.** Tiles and cards round at 12, boxes,
  rows and editor blocks at 8, all in the same greys; pop-ups are as wide
  as what they show, not their longest choice; on the Automatic tab each
  switch sits top right, on its title's line. Formats are named one way
  everywhere (*WebP*, not *WEBP*), sizes say *px* (*800 px wide*), the
  Convert button says what the sheet says (*Convert 1 image*), the Folders
  list says what the When pop-up says, and *All 21 changes…* says what it
  shows. In Folders, a path in your home starts with *~*, and the example
  is a file the folder's rule takes: the newest there, or a made-up one.
  A habit already covered by a watched folder says which, and why, on its
  tile. The key recorder says each sign with its name (*⌥ Option ⌘
  Command*); a preset started from a habit says *Takes PNG*, once. An
  undone result card and the editor's empty description read at 4.5:1 or
  more; the ⋯ on a preset takes a click anywhere in its 24 points.
  The quality number is set and read in the preset editor alone: History,
  preset cards, Folders and habits say *JPEG* or *800 px wide*, not *Q85*.
  Orange never says a thing by itself: a size bigger than the original reads
  *3.8 MB, bigger*, and a sign the Names tab refuses is marked ✕.
  History has more room: taller rows set further apart, more space between
  the time, the picture and the sentence, and more above each day's title
  and above *You do these often*.

- **History reads like a diary.** One sentence a moment, the latest first,
  under Today, Yesterday and the date: *scatto1.png became JPEG, 800 px
  wide*, and under it in grey where it went, how much lighter it is and who
  started it (*by the menu over the file*, *by Convert*, *by Automatic*,
  *by the folder Foto*), with a small square for each. A row reads time, square,
  pictures of what was made, sentence: the pictures only for files still
  there, in a column of their own, so every sentence starts at the same
  place. Several are a deck of cards, a little crooked, with *+5* where
  there are more than three; under the pointer the deck opens as a fan in
  its column, or, chosen in Settings › General › Appearance (*Pictures in
  History*), in a row of larger cards floating over the sentence. With
  Reduce Motion the deck fades open instead of springing. Files converted together with the same steps are one sentence
  (*3 images became JPEG*); a click shows each of them under it, another
  hides them. What was not done says so beside an orange dot. Under the
  pointer, Undo and Show, and nothing on the right otherwise; Undo on many
  files works away from the window and says *Undoing…* meanwhile. Once
  undone the row fades, says when and what is back, and offers Run again: a
  dropped folder again as the folder, subfolders and all. The words of a file's name that were
  done are in the sentence, as the conversion took them. Conversions from
  before this version have no square: who started them was not written
  down, and it is not guessed. Unlabeled for now too, with no square:
  conversions from the command line, the MCP server and Shortcuts, and a
  word clicked in the list. The page scrolls inside the window.
- **You do these often.** The same steps done by hand five times or more in
  a week show at the top of History, two at most: *PNG → JPEG, 800 wide,
  5 times this week, always into Foto, always by hand.* Make it a preset
  saves it once, taking only PNGs, as was done, and says every place it is
  now offered (*in Convert, in Folders and in the menu over the file*).
  *Watch Downloads for it*, where all the originals came from the same
  folder, watches that folder with that preset, made the same way if it
  was not yet; the copies go where they went, or into the folder itself.
  A folder that cannot be watched is said on the tile, and nothing is made. The × sets one aside for good. Steps already saved as a
  preset are not offered.
- **A new preset can start from them.** New preset… (⌘N) offers the same
  habits in a strip at the top, three at most: one click fills the steps,
  the name and the formats it takes (*PNG only, like what you did*), and
  nothing is saved until Save. With no habits the editor is as it was. A
  preset of a kind that takes only some of its formats keeps them when it
  is saved from the editor, where they were dropped; opened and saved
  untouched, it keeps them exactly, in their order, and is not changed.

- **Show the result: four ways, and the quietest on a new Mac.** Settings ›
  General › What you see › Result. Upgrading from 0.3.2 keeps *A line in the
  corner*; only a Mac with no Forge settings starts with *Only when
  something is not done*. *Only when something is not done* shows
  nothing when every word was done, and otherwise a dark line in the corner
  with each word that was not (`✗ _zzz not a word Forge knows`) or what went
  wrong. *A line in the corner* shows the file's name, the words that were
  done in green and the others crossed out, and Undo. *Next to the file* is a
  small label, `✓ _800px ✗ _gray ↶`, beside the file in the Finder, or
  beside the pointer. *From the notch* comes down out of the notch, or the
  top of the screen on a Mac without one. Each says the words as they were
  typed, with the sign chosen; a click opens History, a right click offers
  Show in Finder, Open and Show in History; it stays while the pointer is on
  it and goes five seconds after it leaves. A question, or help, still has
  its room in the corner. The old card, with its sizes, ⋯ and ✕, is gone.
  With nothing shown, ⌘Z in the Finder is the Finder's; ⌘Z in Forge and
  History still undo.
- **Goes to is one pop-up**, as the Save panel's Where: *Next to
  holiday.png*, *Replace holiday.png*, the last three folders chosen, and
  *Choose folder…*. Beside it, one line says what becomes of the original;
  for a folder, whether the originals are kept or removed. In Convert it
  fits the window without scrolling.
- **Quieter titles where nothing is asked.** "Or one of your presets" in
  Convert and "For you" in the menu beside the pointer are small grey
  titles, with no box and no picture: the questions keep theirs.
- **Two formats at most on a preset's card.** Beside In Convert, as on the
  Store's card, then +N for the rest, with room between them and the switch.
- **Folders: the list, and the one chosen beside it.** On the left every
  watched folder with what it does in a line, `Its name asks → as its name
  says → next to it`, or Paused. On the right, always open: When, with In
  subfolders too; Makes; Goes to, the same pop-up as Convert; and For
  example, a real file in the folder and what would come of it, worked out
  from those settings. Add folder… watches the folder chosen and shows it
  there, in place of the sheet with five questions. When has two answers:
  Anything arrives, or Its name asks, which is a file renamed to
  `photo_800px` or put into a folder named `Trip_800px`. In subfolders too,
  ticked, hears every folder inside it. A folder set up to wait only for a
  rename, or only for a named subfolder, now hears both.
- **Settings, one thing to a box.** Five tabs, each a few tiles with an
  icon, a title, a grey line and the switch or control it needs. General
  draws where progress and the result show as they are set; Conversions
  draws the four ways a picture fits a size, and quality is a slider from
  Smaller file to Better picture. Show in the Dock reads the way it works.
- **Names, a tab of its own.** `photo_800px.jpg` written large, with the
  sign itself a box to type another in: one the rule refuses leaves the
  last that worked and says why. Then how new files are named, and the
  switch for converting when an extension is changed by hand, with the
  folders where it works.
- **Keys to hold, recorded.** Click it, hold the keys, let go: they are
  kept. Esc, a second click, or leaving the window leaves them as they
  were, and nothing typed elsewhere is taken. Not in these apps shows each app with
  its icon, with + and − under them.
- **Author and location, in plain words.** Keep them, Remove the location,
  Remove them: in Settings, in presets, on their cards and in `forge`.
- **Drawings move only when looked at.** In Settings and in the lesson,
  they are still until the pointer is over them.
- **The window, redrawn.** Every screen is built from the same pieces, with
  the same corners, spacing and type: Folders, History, Presets, the Store,
  Tools and Settings. The window opens at 1100 × 720, wide enough for every
  column. History shows each conversion's kind, formats and sizes, with one
  ⋯ per row; a card clicked in the corner opens History on its row. Presets,
  the Store and Tools are the same card. Settings fits each tab, every group
  titled. The menu bar's window keeps its actions in sight, not only under
  the pointer.
- **The Convert sheet, simpler.** Goes to is one control with a sentence
  that shows where the file will land. Formats are written as they are
  (JPEG, not jpeg). What makes a file lighter is called **Compress**, not
  Make lighter: a lighter picture is a brighter one.
- **Undo in the editor.** A block removed, a step moved or the kind of file
  switched can be undone, and the File menu's Undo and Redo say what they
  undo. Switching the kind dims the steps that no longer apply instead of
  deleting them; Save asks before it leaves them out.
- **The card in the corner undoes what it shows**, says when something
  failed, and never goes without a word. While a name is being typed in the
  Finder, ⌘Z is left to the Finder.
- **The menu beside the pointer looks like the Convert sheet.** The menu that
  comes up while a file is dragged with Shift, or renamed with `_ask`, keeps
  its large numbered tiles, but its questions have the sheet's titles and
  icons, what is chosen is blue with a tick, and its button says what it
  converts ("Convert 1 image"). Both offer the same formats in the same
  order, without the one every file already is, and the menu's first steps
  are the sheet's first steps.
- **One glass for everything that floats.** The menu, the cards in the corner,
  the `_help` list, the lesson and the drop zone are made of the same veiled
  glass with the same corners.

- If nothing you typed in a rename is a word Forge can use on that file,
  nothing is converted, and the card says why. A watched folder with a preset
  of its own used to convert the file anyway.
- A number typed after a name (`beach_01.jpg`) is part of the name, and
  nothing is said about it.

### Fixed

- **One memory warning, and a file at a time for the rest of the day.**
  Forge converts fewer files at once while the Mac is short of memory. It
  was told when that began and never when it ended, so it stayed at one
  until it was quit. It goes back up now.
- **The menu beside the pointer came after the hand in jerks.** Every time
  what was held passed from one choice to the next, the whole list of
  choices was worked out again, formats sorted and all. It is worked out
  once. And the menu keeps still now: a choice lights up under what is
  held, and nothing grows, unfolds, folds away or fades.
- **Files of several kinds, let go on the menu.** Dragged together with the
  key held, a photo, a sound and a PDF brought up *Each its usual way*, and
  letting go on it did nothing: it could only be clicked. It takes them now,
  as a format takes one file.
- **Reading a name took half a second.** A name ending in a word Forge does
  not know, `IMG_0001_edit.jpg`, was read by making thirty patterns again
  for each of a few hundred guesses at what was meant. A folder of 500 such
  files kept Forge busy for six and a half minutes; it takes under four
  seconds now. The check for a full disk before each file is seven
  thousandths of a second shorter as well.
- **The first lesson's drag, with Shift held first.** The Finder adds to what
  is selected when Shift is down before the click, so the recording renamed
  a step earlier came along with the picture and the menu had no formats to
  let go on. The lesson now selects the picture alone when it asks for the
  drag.
- A move on a disk that has no Trash, a network share or some cards, failed
  and took what it had just made away with it. The original is deleted
  there, as the Finder does and as Forge did before.
- A Redo that could not finish left the row with neither Undo nor Redo and
  the original in the Trash. What it had moved goes back, and the row can be
  tried again.
- A conversion from the drag menu that failed after the menu was put away
  said nothing. It now says so on a card.
- With shaking as the way to bring the menu up, one shake kept asking for the
  rest of the drag: a menu closed came straight back.
- A 20-bit lossless recording made into WAV or AIFF asked for 20-bit samples,
  which cannot be written. It comes out at 24.

- **A WebP lost everything the photo said about itself.** Camera, moment and
  place came through into a PNG or a HEIC and not into a WebP. They come
  through now, and taking the place or everything out works the same way.
- **Crop 9:16 was gone from what a video is offered.** One change of each
  kind is offered, but each crop shape counts as its own: a film has Crop 1:1
  and Crop 9:16 again, here and in the menu over a file, and still one speed.
- **A document was offered nothing to do but SHA-256.** What the Convert
  window offers to do now follows the format chosen: an RTF to be a PDF can
  be divided page by page, turned, cut down to some pages or locked, and the
  conversion makes the PDF first and then does it, from the command line too
  (`--to pdf --do splitpages`). A change the new format has no use for is let
  go when the format changes.
- **Copies did not say what was done to them.** `photo_flip.jpg` and
  `photo_mute.mov` in one folder came out as `photo.jpg` and `photo 2.mov`.
  A copy now keeps the word with a dash, `photo-flip.jpg`, `clip-mute.mov`,
  which is not read as an order the next time (with `-` as the sign for
  words, it is `_flip`). A file renamed in place to ask is still given back
  its old name, and a word that asks, such as `_askpassword`, is not kept.
- **The first page sorted last.** A PDF made into pictures, an animation
  or a film taken apart into frames came out as `three.png`, `three-002.png`,
  `three-003.png`, and the Finder put the first after the rest. Every page
  and frame is numbered now, the first too: `three-001.png`. One page alone
  has no number.
- **`--move` deleted the originals.** They now go to the Trash, from the
  command line and from a folder set to remove them, and the help says so.
- **A picture at 1 DPI made a PDF page 1,600 inches wide.** A density under
  36 counts as 72, and no page goes past the PDF limit. Documents become PDF
  on the paper this Mac prints on (A4 in Italy, not Letter), and photos joined
  to a PDF fit its pages, without CoreGraphics errors on the screen.
- **History said what the folder's preset would do, not what was done.** A
  file put into `Trip_500px` came out 500 px wide and History said 1080 × 1080;
  Run again made 1080 × 1080. History now keeps what the words made of it.
- **A name was not enough from the command line.** `forge convert
  holiday_800px.jpg` said "Nothing to do"; the words in a name now count on
  their own, and `--do` takes every word a name takes, with "Did you mean"
  for one it does not know. In a folder, a word Forge does not know is said,
  not passed over.
- **`--dry-run` said things a run then did not do.** It now does the work on
  copies out of sight, says where each file would go, and fails and skips the
  way a run would. Every file a conversion writes is listed, so a PDF made
  into pages says three files, not one.
- **Files grew when nothing asked them to.** A JPEG made into JPEG, a PNG
  into PNG, or a photo already under `_max2MB` keeps its bytes; `_nogps`,
  `_privacy` and the other words that only take metadata out keep every pixel
  of a JPEG. A 720p video made 720p keeps about its own size instead of
  doubling, and audio quality grows from 1 to 100 instead of stopping at 50.
  A 16-bit sound stays 16-bit.
- **Names said the wrong thing.** A new JPEG ends in `.jpg`, as Settings
  showed; a size already in the name is not added again (`photo_600px.jpg`,
  not `photo_600px-600.jpeg`); a resize is named for the width it made.
- **CSV to JSON sorted the columns and wrote numbers as text.** Columns and
  keys keep their order and numbers stay numbers; `00184` stays text.
- **A trim past the end made a 1-second clip without a word.** It keeps what
  there is and says so; a start past the end is refused with the clip's length.
- **The command line told problems in many ways.** A folder that cannot be
  written is said plainly with exit 1; an empty file says it is empty; a text
  file named `.png` says it holds text; `--overwrite` says where each original
  was kept, named by local time; `--resize 100%`, `--jobs 0`, a file given
  twice and "It is 1x already" are told as what they are; the help lists every
  value an option takes; `formats` lists MP3 where it can be written.
- **The Convert window counted files already done.** With one of three done
  it says "Convert 2 files…" and offers only those. A sound shows its length,
  a single picture shows what each format would weigh, "14 kB written,
  32412% larger" is now "bigger", and the Type column is in one case.
- **The Store and Settings said things a little wrong.** "Up to 1280 px", not
  "1280 × 1280 px", for a box a picture fits inside; `_compress` instead of
  `_lighter` (still read); raw formats listed once each; tool lines no longer
  cut off; "a frame around it"; the Quality slider shows its number; labels in
  General and Automatic fit. "PNG → JPEG" and "PDF → JPEG" are offered only
  for PNG and PDF, and suggestions never reach past a clip's end.
- **"Start Next Conversion" in the File menu** now reads like the bar's
  "Start now": Start in 15 minutes, in 1 hour.

- **Results came up without moving.** A card in the corner, beside the file
  or out of the notch was already there when its panel came up, so it never
  slid or grew in: it now comes in once the panel is on the screen. Out of the
  notch it also waits for the work shown there, which it used to cover before
  its hammer had been seen. And over a choice in the drag menu, the picture
  now changes with the line under the name, not after it.
- **The menu brought up while dragging did not always go**. Dropped on the
  menu, Esc did nothing, because the app the file came from took the keyboard
  back as its drag ended; the menu now takes it again. And a click elsewhere
  left a menu that was converting on the screen until it was done: it now goes
  at once, and the conversion finishes out of sight.
- **The finished menu stayed only 5 seconds**, even with the pointer on it
  while its result was being looked at. It now stays while the pointer is on
  it and goes 5 seconds after it leaves, as a card in the corner does.
- **A PNG and a JPEG together could not become JPEG from the menu**: it left
  out every format any of the files already was. Now it leaves out only one
  they all are.
- **Sizes in English everywhere.** On a Mac set to another language, the menu,
  the editor's preview and the Store's tools wrote "3,8 MB" beside English
  words; they now write 3.8 MB, like the rest of Forge.
- **The lesson could not be finished with another sign.** With `@` chosen in
  Settings it still asked for `_scan` and heard only `_scan`. It now writes
  and hears every word with the sign that was chosen, as the welcome does.
- **One name for one thing.** History, not Recent, in the menu bar; Replace
  the original, Choose folder…, Save as preset and Folders
  everywhere; Convert, not Quick convert; one phrase for each choice about
  author and location (*Keep them*, *Remove the location*, *Remove them*),
  the same in Settings and in the step, and on its chip (*author and
  location kept*, *no location*, *no author or location*) here and in
  `forge presets`; a file left alone "would not be any smaller", not lighter.
- **Esc and Return where they were missing.** Esc closes a finished Cut,
  Return covers in the privacy review, and the drop zone's × shows without
  the pointer over it.

- **A hidden Forge came back when a watched folder converted.** Hidden with
  ⌘H, Forge's window returned over the Finder as soon as the sign in the
  notch or the card after a conversion came up. Those now come up on their
  own and Forge stays hidden. (#63)
- **Why a file failed is read whole.** In the Convert list the reason was
  cut to a few letters in the Status column; it is now a second line under
  the file's name. (#65)
- **An audio preset takes a film.** "Audio → M4A" refused a video; an audio
  preset now makes a film's sound, and is offered when a video is dropped.
  A watched folder set to an audio preset takes films too. (#66)
- **A name undone and typed again was not heard.** After ⌘Z, giving the
  original the same name again converted nothing until Forge was reopened.
  (#87)
- **The Words list said "do it" for a word it would only copy.** Where the
  Finder may not be asked, every row now shows the sign for copying. (#88)
- **Two Capabilities cards promised too much.** The office card no longer
  names Kindle formats, which only calibre makes, and the Documents card
  says Markdown is read, not written. (#62)
- **A WebP lost its colour profile.** A Display P3 photo from an iPhone made
  into WebP came out with no profile and was shown as sRGB, flatter than the
  original. The profile now goes into the WebP, as it already did into JPEG,
  PNG, AVIF and HEIC, with a resize and with `_privacy` too.
- **A preset made while Forge runs is heard in folder names at once.** A
  folder called by a preset's own word, `clients_web`, was only known for
  that from the next time Forge was opened, or the watched folder was
  switched off and on.
- **A folder added around a watched one is refused where it would take it
  in.** Adding `Pictures` with its subfolders, with `Pictures/in` watched
  already, put two watchers on the same files.
- **Opening Forge again brings its window.** Opened from the Finder, Spotlight
  or the Dock while it ran with no window up, Forge came to the front and
  showed nothing.
- **A size asked for cost more quality than it had to.** `_300KB` went down
  in fixed steps and stopped at the first that fitted: a 1.1 MB photo came
  out at 209 KB. Forge now looks for the best quality that fits, and where
  quality is not enough, for the most pixels that fit: the same photo comes
  out at 260 KB, and one more point of quality would have been 304.
- **A size that could be reached was sometimes given up on.** The search
  ran out of tries before it ran out of room, so `_10KB` on a large photo
  failed where a smaller picture would have fitted. It now goes as far as
  the smallest Forge makes.
- **A folder did not say when a file was left over its size.** A file that
  could not be made as small as the folder's name asks was copied as it was
  and counted as "copied unchanged". It is still copied, so the folder is
  whole, and now it is said: "1 image over the size asked for, copied
  unchanged", with the reason under it, and `forge convert` exits with an
  error.

- A screenshot made smaller kept the DPI it had, so a 1200 pixel picture
  still marked 144 DPI opened at half its size in Preview and landed small
  in Pages and Keynote. It now comes out at 72 DPI, or at 144 after `_2x`. A
  picture for print keeps its DPI. (#69)

## 0.3.2 - 2026-12-01

### Fixed

- **An original could be lost on a full disk.** Moving a picture onto a disk
  without room for it wrote an empty or cut-short file, reported it converted,
  and deleted the original. An original is now deleted only after everything
  that replaces it is there, not empty and whole; room is checked before
  writing; and a full disk, a read-only folder and a name too long each say
  what they are. No conversion is turned down for the size of its original:
  whether a file fits is found out by writing it.
- **Stop could close Forge.** Pressed in the instant a film began, it made
  macOS end the program.
- **A recording could be sent to Apple.** Transcription asked for on-device
  recognition only where the language had a model on the Mac, and used
  Apple's servers otherwise. It now only ever runs on the Mac, and a language
  whose model is missing is refused, with where to add it.
- **A tool could fetch what a document linked to.** Every tool Forge runs
  (ffmpeg, pandoc, LibreOffice and the rest) now runs with no access to the
  network.
- A file name at the 255-character limit is shortened instead of refused.
- Blender on an Intel Mac was offered as 5.3.0; it is 4.5.9.
- `forge --version` said "development build" when the command was a link on
  the PATH, which is how the README and Homebrew install it.
- What `forge` left behind when it was killed is taken away by the next
  Forge to start work. Only the app did that, at launch.
- `forge` stopped with `kill` exits 143, not Ctrl-C's 130.
- Noise with `.png` on the end is told it is not a picture, not that it is
  "incomplete" and to wait for the rest.

### Added

- **Shortcuts lists the Convert Files action.** It was written in 0.2.0 and
  never appeared: Shortcuts reads an action from a folder in the app that
  the build did not make. It does now.
- **A folder is converted whole.** Drop `delivery_800px_privacy` on the
  window, the Dock or a preset, or rename a folder in a watched folder, and
  every file inside takes the words in the names above it. `forge convert`
  and the MCP server take a folder too, and `--dry-run` says what would happen.
- The disk image opens on an arrow to Applications and a file called
  "Open Me First", with what to do when macOS stops the first launch.
- macOS says why Forge wants a folder when it asks about Desktop, Documents,
  Downloads, a plugged-in disk or a network disk.
- `THIRD_PARTY_NOTICES.md`, with the licence of everything that is not Forge's.

### Changed

- A conversion goes beside its original unless told otherwise, under a name
  that is free. Convert no longer waits for a folder to be chosen, and
  `forge convert` no longer needs `--out`.
- `_ask` in a name asks in any watched folder. It was read only where **Only
  when renamed** was on.
- The README, the site and the Capabilities screen say what Forge does today:
  no drop on the menu bar icon itself, no Shortcuts action yet, starter
  presets rather than other people's, and WebP without JPEG XL.
- The disk image's volume is called "Forge", without the version.

## 0.3.1 - 2026-11-26

### Fixed

- A file renamed in the Finder is converted at once. A file that another
  program was only reading was waited for as though it were still being
  written, for up to five minutes.

## 0.3.0 - 2026-11-25

### Added

- **A welcome.** The first launch makes a folder of real files in the Finder
  and walks through renaming one, with sound.
- **The notch.** On a Mac that has one, a dragged file opens it, the menu of
  what the file can become comes out of it, and it says what Forge is doing.
- **Twenty-seven more words**, from `_scan` and `_voice` to `_askpassword`
  and `_tables`. Everything Forge does to a file is in the Convert window too,
  and is a preset that is ready.
- **Tools without Homebrew.** ffmpeg, pandoc, WebP, LibreOffice, calibre,
  DuckDB, Blender and Typst are downloaded from whoever makes them and checked
  against a fingerprint.
- Fifty more formats read and written by Forge itself. Office files are drawn
  the way macOS draws them; Adobe, CAD and other 3D files are opened.
- One Store, for presets and tools, and Settings in a window of its own.
- The menu bar keeps what was made last.

### Fixed

- A damaged file is refused instead of closing Forge.
- No saving is claimed for what is not the same file in another form.

## 0.2.2 - 2026-11-23

### Added

- A tool a file needs can be installed from where the need is, and what an
  installed tool writes is offered in the Convert sheet.
- **Same as Last**: one remembered conversion for each kind of file.
- A file an "Only if" leaves alone is Skipped, not Failed.

### Fixed

- A wallpaper called `_4k` was shrunk to four kilobytes.
- Documents lost their links, footnotes, pictures and tables; films lost
  soundtracks and subtitles; a song lost its cover and an audiobook its
  chapters.
- Cut-off files were converted as if whole.
- Films and recordings macOS could not read were refused while ffmpeg sat
  installed.
- A watched folder missed what arrived.
- The sheet offered conversions it then refused.

## 0.2.1 - 2026-11-22

### Fixed

- A move could lose the original, and a name could leave its folder.
- Removing the location left the city; identifying details stayed in
  pictures and PDFs.
- A transcript kept only its last minute, and recordings transcribed together
  were refused.
- A merge lost pages, and a locked PDF came out blank.
- Pictures came out the wrong shape, with a line down the edge, or on their
  side.
- A data file could crash Forge.

## 0.2.0 - 2026-11-22

### Added

- **Say it in the name.** Rename a file in a watched folder and it becomes
  what you called it.
- **The preset editor**, in the shape of Shortcuts: blocks, **If**, splits
  that are joined again or merged into one PDF, and a preview of the sample
  file after each step.
- Watched folders, History with undo, and a gallery of presets.
- `forge` on the command line and `forge mcp` for assistants, sharing the
  app's presets and history.
- Transcription, reading aloud, text recognition, privacy filters and a size
  ceiling that is measured, not hoped for.
- Files reach Forge from the Dock, Open With and Services.

### Fixed

- Video and audio conversions, which crashed the app in 0.1.0.
- Replacing an original read and wrote the same file, and destroyed it.
- Ctrl-C stops a conversion and leaves nothing behind.

## 0.1.0 - 2026-07-12

The first release: pictures converted with Apple's frameworks, in a window
with presets. Apple silicon only.
