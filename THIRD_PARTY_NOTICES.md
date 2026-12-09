# Third-party notices

Forge is MIT licensed ([LICENSE](LICENSE)). This file is about everything in
or around it that is somebody else's.

## Inside the app

One library is compiled into Forge, and one framework is carried in the app,
in `Contents/Frameworks`:

| | Version | Licence | Source |
| --- | --- | --- | --- |
| [swift-argument-parser](https://github.com/apple/swift-argument-parser) | 1.3.0 or later (1.8.2 in release 0.3.2) | Apache 2.0, with the Runtime Library Exception | https://github.com/apple/swift-argument-parser |
| [Sparkle](https://github.com/sparkle-project/Sparkle), which brings a newer Forge to the one installed | 2.10.1 or later | MIT, and the licences of what it is built with, all in its `LICENSE` | https://github.com/sparkle-project/Sparkle |

Everything else Forge does, it does with frameworks that are part of macOS.
The disk image holds the app and nothing more: no tool below is in it.

## Fetched when you press Download

The Store's **Tools** shelf can fetch these. Each one comes from whoever
makes it (ffmpeg from the Jellyfin project, which builds it for the Mac),
over HTTPS, at the version below; Forge compares its SHA-256 with
the one written in `Sources/Forge/Services/Toolbox.swift` before using it and
throws it away if they differ. It is kept in
`~/Library/Application Support/Forge/Tools`, and run as a program of its own,
with no access to the network. Forge does not contain, change or pass on any
of them, so each stays under its own licence, which is its makers' to state
and yours to read:

| Tool | Version | Licence | Fetched from | Source and licence text |
| --- | --- | --- | --- | --- |
| ffmpeg (the jellyfin-ffmpeg build) | 8.1.3-2 | GPL 3 | github.com/jellyfin/jellyfin-ffmpeg | https://github.com/jellyfin/jellyfin-ffmpeg |
| pandoc | 3.14 | GPL 2 or later | github.com/jgm/pandoc | https://github.com/jgm/pandoc |
| webp (cwebp, from libwebp) | 1.6.0 | BSD 3-Clause | storage.googleapis.com/downloads.webmproject.org | https://chromium.googlesource.com/webm/libwebp |
| LibreOffice | 26.8.3 | MPL 2 | download.documentfoundation.org | https://www.libreoffice.org/about-us/source-code/ |
| calibre | 9.19.0 | GPL 3 | github.com/kovidgoyal/calibre | https://github.com/kovidgoyal/calibre |
| DuckDB | 2.0.1 | MIT | github.com/duckdb/duckdb | https://github.com/duckdb/duckdb |
| Blender | 5.3.0 (4.5.9 on an Intel Mac) | GPL 3 or later | download.blender.org | https://projects.blender.org/blender/blender |
| Typst | 0.15.1 | Apache 2 | github.com/typst/typst | https://github.com/typst/typst |

The window that asks before a download names the tool, its version, its
size, where it comes from and its licence.

## Used if you already have them

Forge also looks for tools you installed yourself, with Homebrew or any
other way (in `/opt/homebrew/bin`, `/usr/local/bin`, `/opt/local/bin` and
your `PATH`), and uses the ones above when it finds them, along with
`tesseract` (Apache 2.0) for reading text in more languages. Those are run as they are: Forge does not check their
version or their fingerprint, because they are yours.

## Pictures

The photograph of a harbour in the README's animation is by Tyler Wanlass,
from Unsplash, under the Unsplash licence.

## The website

The site's typefaces are under the SIL Open Font License; the text is in
`media/fonts/OFL.txt` on the `gh-pages` branch.
