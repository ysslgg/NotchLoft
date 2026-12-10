<div align="center">

**English · [Français](README.fr.md)**

<img src="Resources/AppIcon-1024.png" width="128" alt="NotchLoft icon">

# NotchLoft

**Your clipboard and tools, hidden in your MacBook's notch.**

A visual clipboard history, keyboard quick paste, a screenshot shelf, a file tray, a file converter, battery and system stats, a Pomodoro timer and notch announcements: hover the notch and everything is there.

[![Download NotchLoft](https://img.shields.io/badge/%E2%AC%87%EF%B8%8E%20Download-NotchLoft.dmg-2F6BF2?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/ysslgg/NotchLoft/releases/latest/download/NotchLoft.dmg)

![Latest version](https://img.shields.io/github/v/release/ysslgg/NotchLoft?color=2F6BF2&label=version)
![Downloads](https://img.shields.io/github/downloads/ysslgg/NotchLoft/total?color=7C5CFF&label=downloads)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-444?logo=apple&logoColor=white)
![Apple Silicon and Intel](https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-444)

<br>

<img src="docs/clipboard.png" width="560" alt="The clipboard in the notch: color, link, image and text cards">

<sub>Clipboard</sub>

<img src="docs/quickpaste.png" width="560" alt="Quick paste: keyboard search with ⌃⌘V">

<sub>Quick paste (⌃⌘V)</sub>

<img src="docs/preview.png" width="560" alt="A color preview under the notch, with HEX, RGB, CMYK and HSL">

<sub>Preview</sub>

<img src="docs/library.png" width="720" alt="The library: collections, types, apps and a clip's details">

<sub>Library</sub>

<img src="docs/shelf.png" width="480" alt="The shelf: your latest screenshots hanging on a clothesline">

<sub>Screenshot shelf</sub>

<img src="docs/files.png" width="440" alt="The file tray: files hanging on the clothesline">

<sub>File tray</sub>

<img src="docs/converter.png" width="480" alt="The file converter: pick a format, with a description on hover">

<sub>File converter</sub>

<img src="docs/system.png" width="440" alt="Battery and system: battery, CPU, memory, memory pressure and disk">

<sub>Battery & system</sub>

<img src="docs/pomodoro.png" width="440" alt="The Pomodoro timer: ring, phase, sessions and the week's focus minutes">

<sub>Pomodoro</sub>

<img src="docs/announcements.png" width="400" alt="An announcement in the notch: the Mac is charging, with an animated fill">

<sub>Notch announcements</sub>

<img src="docs/welcome.png" width="460" alt="The welcome screen and its one-minute tutorial">

<sub>Welcome & tutorial</sub>

<img src="docs/permissions.png" width="460" alt="The permissions checker: what each macOS permission enables, and its status">

<sub>Permissions checker</sub>

</div>

## Features

### 📋 Clipboard
- **Everything is kept**: text, links, code, colors, images, files. Each copy becomes a card that shows its content (the color, the image, a preview of the document…), with the app it came from and the time.
- **Click to paste** straight into the current app (or just copy, your choice), **drag and drop** into any app.
- **Quick paste**: **⌃⌘V** opens the notch with search, and you pick with the keyboard (← → choose, Space preview, ↩ paste, ⇧↩ paste as plain text, Esc close). The shortcut can be changed in the menu.
- **⌃⌘1 to ⌃⌘0** paste your 10 latest copies without opening anything.
- **Search** in the text, the app name… and the **text inside images** (OCR, on your Mac).
- **Filters** by type, by source app, and by **collections** you create (ideas like Prompts, Snippets or Inspiration are suggested when you create one), plus **favorites**.
- **Large preview** under the notch (eye button or Space). For a color: HEX, RGB, CMYK and HSL, ready to copy.
- **Copy as** plain text, UPPERCASE, lowercase or Capitalized.
- **Text shortcuts**: give a clip a trigger like `;hello`, type it anywhere and it's replaced by the clip.
- **Multi-copy**: ⌘-click several cards (text, images, files), then "Combine" to paste them all at once.
- **Delete** any clip on its own (trash button on the card, in the preview, or ⌘⌫ in quick paste), or **clear everything** in two clicks (favorites are kept; right-click for everything).
- **A small animation** in the notch each time you copy something: it widens for a moment with a preview of the clip and a checkmark (can be turned off).
- **Every button shows its name** when you hover it.
- **Reminders** on a clip: in 15 minutes, in 1 hour, this evening, tomorrow, at the date you choose, or when you return to the app it came from.
- **Color picker** to grab a color on screen, **text capture** to copy the text in an area of the screen, quick **notes**.
- **Library** in a window: your whole history sorted by day, collections, types, apps, and each clip's details (edit the text, name, shortcut, collections, reminder).
- **Privacy**: everything stays on your Mac. Passwords from password managers (1Password and others) are never recorded; detected sensitive content (card numbers, IBAN, API keys, passwords) is masked, never written to disk and forgotten after 2 minutes.
- **Rules**: maximum size for images and files, skip images or files, pause capture.

### 🧷 Screenshot shelf
- Your latest captures (up to 30) hang on a clothesline with clothespins. Scroll left or right to see the others.
- **Everything goes in**: screenshots, **screen recordings** (with their duration), and captures copied to the clipboard (⌃⇧⌘3 / ⌃⇧⌘4).
- **Animation**: each new capture flies to the notch right where macOS's own thumbnail disappears, and the notch opens for a moment to show it.
- **Instant captures** (menu bar menu → Tools): turns off macOS's floating thumbnail, so each capture lands in the shelf the moment you take it instead of ~5 seconds later.
- Click to open, **drag and drop** into any app, a **cross** on hover that moves the capture to the Trash (so it disappears from your Desktop too, and you can still recover it from the Trash), right-click to copy, show in Finder, or remove it from the shelf only (the file stays untouched).

### 📥 File tray
- Drag a file or folder onto the notch: it opens by itself and the item hangs on the clothesline.
- Take it back later by dragging it into any app. Nothing is copied or moved: these are shortcuts to your files.
- Click to open, cross to remove, right-click to show in Finder or copy its path.

### 🔄 File converter
- Drop a file (or several) on the notch, pick the format you want, done: the result lands next to the original, never overwriting anything.
- **Hover a format to see what it is** (quality, size, compatibility) before you choose.
- **Images** (PNG, JPEG, HEIC, TIFF, GIF, BMP, JPEG 2000, AVIF, WebP*, ICO, ICNS…) → other images, PDF, or text (OCR). Camera RAW and PSD files can be read too.
- **PDF** → one image per page, text, or OCR for scans; several PDFs can be merged.
- **Audio** (WAV, AIFF, MP3, M4A, FLAC, OGG…) → M4A, lossless M4A, WAV, AIFF, CAF, FLAC, AAC (+ MP3, OPUS, OGG, WMA, AC3 with ffmpeg).
- **Video** (MP4, MOV, MKV, AVI, WebM…) → MP4 1080p / 720p / 480p, HEVC, MOV, M4V, animated GIF, a frame as PNG/JPEG, or just the sound (+ MKV, AVI, WebM, WMV, FLV, MPEG-2 with ffmpeg). An animated GIF can become an MP4.
- **Documents** (DOCX, DOC, ODT, RTF, HTML, TXT, Markdown…) → each other, plus PDF; Markdown is rendered to HTML.
- **Data** (JSON, plist, CSV, TSV) → each other, plus YAML, Markdown or HTML tables.
- **Archives and folders** → ZIP, TAR, TAR.GZ, TAR.BZ2, or extract; Base64 encode/decode for any file.
- When you drag a file onto the notch, two zones appear: **hang it in the tray** or **convert it**. Everything runs on your Mac, nothing is uploaded.
- <sub>*Extra formats (MP3, OGG, OPUS, WebM, MKV, WebP output…) appear automatically if [ffmpeg](https://ffmpeg.org) is installed (`brew install ffmpeg`).</sub>

### 🔋 Battery & system
- Battery level, charging state, time remaining, health and cycles, and while charging the **power going into the battery** (W), the **charging speed** (% per hour) and the charger's wattage, plus CPU, memory, **memory pressure** (normal / elevated / critical, like Activity Monitor) and disk.
- **You choose what is shown large**, right in the notch: a small selector next to the tool buttons, or click a tile. Each tile shows a live graph of the last 80 seconds (CPU, memory, memory pressure) or a bar (battery, disk).

### 🍅 Pomodoro
- Focus sessions and breaks (25 / 5 / 15 min by default, all adjustable), with a long break every 4 sessions.
- A ring and a countdown in the tab; **while a session runs, the closed notch keeps the time visible**.
- At the end of a session, a card in the notch shows what's next and your progress in the cycle: **start the break** (or get back to focus), **5 more minutes**, or skip the break. With auto-start, a 5-second countdown lets you say **Not now**. Ignore it and it tucks into a small **Ready ▶** pill next to the notch; hover it to bring the card back. Optional sound.
- Today's focus minutes, your **streak** and a chart of the last 7 days. Controls are also in the menu bar menu.

### 🔔 Notch announcements
- The notch briefly widens to tell you what just happened, each with its own animation: **download finished** (Show), **disk connected** (Eject) and **safe to disconnect**, **charging** with a filling wave, **fully charged**, **low battery**, **AirPods / headphones** connected with their battery, **Caps Lock**, **Wi-Fi** connected or lost, end of a **Pomodoro** session.
- Hover to keep it on screen; hidden in full-screen apps. Each type can be turned off in the menu.

### And also
- **Smooth animations** everywhere: the notch content appears in a cascade, tabs slide, cards bounce in and out, numbers roll.
- **Welcome screen** on first launch with a one-minute tutorial, and a **permissions checker** (menu → Check permissions…) that shows what each macOS permission enables and opens the right place in System Settings.
- **Clear reminders**: the notification says which clip, where and when it was copied, shows its content (or the image), with **Copy** and **Show in library** buttons.
- **Tool buttons** in the notch to switch between tools, the open one in white.
- **English or French**: the interface is in English by default; switch to French from the menu bar menu → Opening & appearance → Language.
- **Customizable** from the menu bar icon: click to paste or copy, card size, filters, shortcuts, OCR, rules, page on open, enabled tools, selection color, haptic feedback, copy animation, launch at login, update checks.
- **Discreet**: no Dock icon; the notch stays invisible until you hover it.
- **For every Mac**: on a Mac without a notch, a simulated notch takes over.

## Installation

1. Download **NotchLoft.dmg** with the button above.
2. Open the DMG and drag **NotchLoft** into **Applications**.
3. On first launch, macOS shows a warning because the app is not notarized. Open **System Settings → Privacy & Security**, scroll down to NotchLoft and click **Open Anyway**.
4. To paste automatically and use text shortcuts, allow NotchLoft in **System Settings → Privacy & Security → Accessibility**.
5. For the shelf, allow access to the screenshots folder (Desktop by default) when macOS asks, and the Downloads folder for download announcements.
6. The welcome screen lists every permission with its status. If NotchLoft isn't in a list in System Settings, click **+** under the list and choose NotchLoft in Applications.

## Limitations

- No iCloud sync and no iPhone app: the app isn't signed with an Apple developer account.
- Automatic paste and text shortcuts need Accessibility access; macOS asks again after an update, because the app isn't signed.
- The shelf can't see captures sent straight to an app (Mail, Messages…): they exist neither as a file nor on the clipboard.
- The app is not notarized by Apple, hence the warning on first launch.
- Personal use only, see the [license](LICENSE).
