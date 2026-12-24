<div align="center">

**English** · [Français](README.fr.md)

<img src="Resources/AppIcon-1024.png" width="112" alt="NotchLoft app icon">

# NotchLoft

**Your clipboard, files, and everyday tools.<br>Right in your Mac’s notch.**

Hover over the notch to find your recent copies, your latest screenshots, and the files you set aside.<br>
Move the pointer away, and it’s just a notch again.

[![Download NotchLoft for macOS](https://img.shields.io/badge/Download%20for%20macOS-2F6BF2?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/ysslgg/NotchLoft/releases/latest/download/NotchLoft.dmg)

[![Latest version](https://img.shields.io/github/v/release/ysslgg/NotchLoft?label=version&color=2F6BF2)](https://github.com/ysslgg/NotchLoft/releases/latest)
[![Total downloads](https://img.shields.io/github/downloads/ysslgg/NotchLoft/total?label=downloads&color=555)](https://github.com/ysslgg/NotchLoft/releases)
![Requires macOS 14 or later](https://img.shields.io/badge/macOS-14%2B-555)
![Runs on Apple silicon and Intel](https://img.shields.io/badge/Apple%20silicon%20%7C%20Intel-555)

<img src="docs/clipboard.png" width="700" alt="NotchLoft open below the notch: a search field, filters, and cards for a copied color, link, image, and text">

</div>

## Installation

**Requirements:** macOS 14 Sonoma or later, on Apple silicon or Intel. On a Mac without a notch, NotchLoft draws a simulated one at the top of the screen.

1. Download [NotchLoft.dmg](https://github.com/ysslgg/NotchLoft/releases/latest/download/NotchLoft.dmg).
2. Open it and drag **NotchLoft** into **Applications**.
3. Open NotchLoft. If macOS blocks it, see [First launch](#first-launch).
4. Follow the one-minute tutorial, then hover over the notch.

NotchLoft has no Dock icon. To open its settings, click the NotchLoft icon in the menu bar.

### First launch

NotchLoft is not notarized: Apple has not run its automated malware checks on the app. Published versions have an ad hoc signature, which lets the app run but does not identify its developer.

macOS may therefore block NotchLoft the first time you open it. Download it only from this repository, and open it only if you trust it. To allow NotchLoft without changing anything for other apps:

1. Try to open NotchLoft once, then close the warning.
2. Go to **System Settings → Privacy & Security** and scroll down to **Security**.
3. Next to the message about NotchLoft, click **Open Anyway**, then confirm.

You don’t need to turn off Gatekeeper or any other macOS protection.

### Permissions

Grant only the permissions you need: the features that don’t rely on them keep working. To check the first five at any time, click the menu bar icon, then **Permissions**. Their names may vary slightly between macOS versions.

| Permission | What it’s for |
| --- | --- |
| **Accessibility** | Pasting directly into the current app, using text shortcuts, and measuring the free space in the menu bar for the Pomodoro timer. Without it, clicking a clip only copies it, and you press ⌘V yourself. |
| **Input Monitoring** | Noticing when you type a text shortcut such as `;hello`. |
| **Screen Recording** | Copying the text from an area of the screen that you select. |
| **Notifications** | Showing clip reminders. |
| **Screenshots folder** (Desktop by default) | Showing your screenshots and screen recordings on the shelf. |
| **Downloads folder** | Announcing finished downloads. |

If NotchLoft is missing from the Accessibility, Input Monitoring, or Screen Recording list, click the magnifying glass in its **Permissions** window to show the app in Finder, then drag it into the list. Some lists also have a **+** button.

An ad hoc signature changes with each version, so macOS may treat an update as a different app and ask for these permissions again.

## Features

### Clipboard history

NotchLoft turns the text, links, code, colors, images, and files you copy into cards, with the time and the app they came from. [Some content is left out](#sensitive-content), and you can set your own limits.

- **Paste in one click** into the app you’re using, or drag the card where you want it. If you prefer, a click can just copy.
- **Search your history**, including app names and the text found in images.
- **See a larger preview** of any clip below the notch. Colors show their HEX, RGB, CMYK, and HSL values.
- **Stay organized** with favorites, collections, and filters by type or app.
- **Combine clips**: ⌘-click several cards, then paste them all at once.
- **Change the format** as you copy: plain text, UPPERCASE, lowercase, or Capitalized.
- **Create clips from more sources**: pick a color on screen, copy text from part of the screen, or write a quick note.
- **Set a reminder** for a clip, at a specific time or when you return to the app it came from.
- **Clean up** one clip at a time, or clear everything except your favorites.

The history keeps your 500 most recent clips. Favorites, and clips with a collection, text shortcut, or reminder, don’t count toward that limit. You can also set a maximum size for images and files, or skip them entirely.

### Quick paste and shortcuts

Press **⌃⌘V** in any app to open the notch with the search field ready, without leaving the keyboard.

| Shortcut | Action |
| --- | --- |
| ← → | Choose a clip |
| Space | Preview, while the search field is empty |
| ↩ | Paste |
| ⇧↩ | Paste as plain text |
| ⌘⌫ | Delete |
| Esc | Close |
| ⌃⌘1 to ⌃⌘9, then ⌃⌘0 | Paste one of your 10 most recent clips, without opening the notch |

You can choose a different quick paste shortcut in the menu. With **text shortcuts**, you give a clip a trigger such as `;hello`, and typing it inserts the clip.

### Library

Browse your whole history in a window, sorted by day, with collections, types, and apps in the sidebar. Select a clip to edit its text, give it a name, or set its text shortcut, collections, and reminder.

### Screenshot shelf

Keep your 30 most recent screenshots and screen recordings ready to drag into any app. The shelf also picks up screenshots copied to the clipboard (⌃⇧⌘3 and ⌃⇧⌘4).

- New captures fly into the notch, which opens briefly to show them.
- Click a capture to open it. Right-click to copy the image, show the file in Finder, or remove it from the shelf only.
- The trash button moves the file itself to the Trash, so it also leaves its original folder.

#### Instant screenshots

Normally, macOS shows a floating thumbnail for a few seconds before saving a screenshot, so the shelf has to wait. Turn on **Instant screenshots** (menu bar icon → **Tools**) to skip the thumbnail and send each screenshot straight to the shelf.

> [!IMPORTANT]
> This option changes a macOS-wide setting. The thumbnail is hidden for all your screenshots, and can stay hidden after you quit or delete NotchLoft.

The screenshot shelf must be enabled to turn on **Instant screenshots**. You can turn them off at any time, even when the shelf is disabled.

To restore the floating thumbnail, turn off this option or press ⇧⌘5 and select **Options → Show Floating Thumbnail**.

### File tray

Drag files or folders onto the notch to keep them at hand, then drag them out when you need them. The tray holds up to 30 items. It only stores their location: the files themselves are not copied or moved.

### File converter

Drop files on the notch, choose **Convert**, then pick a format. Hover over a format to see what it’s best for. The result is saved next to the original, or in Downloads if that folder is read-only. If the name is already taken, NotchLoft picks another one.

<details>
<summary><strong>Supported formats</strong></summary>

<br>

| Convert from | Convert to |
| --- | --- |
| **Images**: PNG, JPEG, HEIC, TIFF, GIF, BMP, JPEG 2000, AVIF, WebP, ICO, ICNS, PSD, camera RAW… | Another image format, a PDF (one per image, or a single file for all of them), or text using OCR |
| **PDF** | An image of each page, plain text, text from scanned pages using OCR, or one PDF merged from several |
| **Audio**: WAV, AIFF, MP3, M4A, FLAC… | M4A (AAC or Apple Lossless), WAV, AIFF, CAF, FLAC, or AAC |
| **Video**: MP4, MOV, M4V… | MP4 (1080p, 720p, 480p, or HEVC), MOV, M4V, an animated GIF of the first 15 seconds, a still frame, or the audio track |
| **Animated GIF** | MP4 |
| **Documents**: DOCX, DOC, ODT, RTF, HTML, TXT, Markdown… | DOCX, DOC, ODT, RTF, HTML, TXT, or a text-only PDF |
| **Data**: JSON, plist, CSV, TSV | JSON, plist, CSV, TSV, YAML, or a Markdown or HTML table, depending on the file |
| **Files, folders, and archives** | A ZIP, TAR, TAR.GZ, or TAR.BZ2 archive, the extracted contents of an archive, or Base64 text (files only) |

The formats offered depend on the file and on your version of macOS.

With [ffmpeg](https://ffmpeg.org) installed (`brew install ffmpeg`), NotchLoft can also create MP3, OGG, OPUS, WMA, AC3, MKV, AVI, WebM, WMV, FLV, MPEG-2, and WebP files. It also needs ffmpeg to read OGG, MKV, AVI, and WebM files.

</details>

### Battery and system

See your battery’s level, time remaining, health, and cycle count, along with CPU, memory, memory pressure, and disk usage. Choose which one to show large. CPU and memory have a live graph covering about 80 seconds.

When your Mac is plugged in, NotchLoft shows the charger’s wattage. While the battery charges, you also see the power going into it, in watts, and the charging speed, in percent per hour.

### Pomodoro timer

Focus for 25 minutes, then take a 5-minute break, with a 15-minute break every four sessions. You can change all these durations and turn the sound off.

- **When a session ends**, a card offers the next step: start the break, take 5 more minutes, or skip the break. If you ignore it, it shrinks to a small **Ready** pill beside the notch, if the menu bar has room.
- **Sessions can start automatically**, after a 5-second countdown that you can stop with **Not now**.
- **Track your progress** with today’s minutes, your daily streak, and a chart of the last seven days.

During a session, the closed notch adapts to the space in your menu bar to keep its icons visible:

- **Room on both sides:** the current phase is on the left, the time on the right.
- **Room on one side:** both move to that side.
- **Not enough room:** the timer stays hidden but keeps running. Open the notch or the menu to see it.

NotchLoft measures this space with the Accessibility permission. Without it, the timer may cover some icons.

### Notch announcements

The notch expands briefly when:

- a download finishes, with a button to show the file;
- a disk is connected, with a button to eject it;
- your Mac starts charging, switches to battery, reaches the charge level you chose, or runs low;
- headphones connect, with their battery level when macOS provides it;
- Caps Lock is turned on or off;
- your connection drops or is restored;
- a Pomodoro session ends.

Hover over an announcement to keep it on screen. In full-screen apps, only low battery and Pomodoro announcements appear. You can turn off each type separately.

### Make it yours

From the menu bar icon, choose which tools to use, the page shown when the notch opens, the card size, the selection color, animations, haptic feedback, and whether NotchLoft opens at login. The interface is in English by default. To switch to French, go to **Opening & appearance → Language**.

## Gallery

<details>
<summary><strong>Clipboard</strong>: quick paste, preview, library</summary>

<div align="center">
<br>

<img src="docs/quickpaste.png" width="640" alt="Quick paste: a search for “appl” finds two links, one of them selected with the keyboard">

<sub>Quick paste</sub>

<img src="docs/preview.png" width="640" alt="A purple color previewed below the notch, with its HEX, RGB, CMYK, and HSL values">

<sub>Preview</sub>

<img src="docs/library.png" width="640" alt="The library window: collections, types, and apps on the left, clips in the center, details of the selected clip on the right">

<sub>Library</sub>

</div>
</details>

<details>
<summary><strong>Screenshots and files</strong>: shelf, tray, converter</summary>

<div align="center">
<br>

<img src="docs/shelf.png" width="640" alt="The screenshot shelf with today’s captures shown as cards">

<sub>Screenshot shelf</sub>

<img src="docs/files.png" width="640" alt="The file tray holding a PDF, two images, and a text file">

<sub>File tray</sub>

<img src="docs/converter.png" width="640" alt="The file converter with a PNG image loaded and the available output formats">

<sub>File converter</sub>

</div>
</details>

<details>
<summary><strong>Mac and focus</strong>: system, Pomodoro, announcements</summary>

<div align="center">
<br>

<img src="docs/system.png" width="640" alt="Battery shown large, above CPU, memory, memory pressure, and disk tiles">

<sub>Battery and system</sub>

<img src="docs/pomodoro.png" width="640" alt="The Pomodoro timer, ready to start a 25-minute focus session">

<sub>Pomodoro timer</sub>

<img src="docs/announcements.png" width="640" alt="An announcement below the notch: the Mac is charging, at 54 percent">

<sub>Notch announcement</sub>

</div>
</details>

<details>
<summary><strong>Getting started</strong>: tutorial, permissions</summary>

<div align="center">
<br>

<img src="docs/welcome.png" width="640" alt="A page of the tutorial explaining how to hover over the notch and use the cards">

<sub>Tutorial</sub>

<img src="docs/permissions.png" width="640" alt="The permissions window listing what each macOS permission is for, and whether it is allowed">

<sub>Permissions</sub>

</div>
</details>

## Privacy

NotchLoft doesn’t require an account, and its source code includes no analytics service. Text recognition and file conversions run on your Mac.

### What it stores

NotchLoft keeps its data in `~/Library/Application Support/NotchLoft`:

- your clipboard history, with the date and source app of each clip, the text found in images, and the names and reminders you add. For copied files, only their location is saved;
- up to 30 images copied to the clipboard that the shelf recognized as screenshots. These can also be in the history: removing one copy doesn’t remove the other;
- the location of the files in the tray.

Settings and Pomodoro statistics are in the app’s macOS preferences. NotchLoft does not encrypt this data itself.

### Sensitive content

NotchLoft tries to keep sensitive content out of your saved history. This is a safeguard, not a guarantee.

- **Content marked as confidential** by the app you copy from, as many password managers do, is not recorded.
- **Copied text that looks sensitive**, such as a card number, IBAN, API key, or password, is masked on its card and left out of the history saved on disk. NotchLoft forgets it after two minutes.
- **A combined clip that contains an item detected as sensitive** is treated as sensitive too. It is masked, not added to your favorites automatically, left out of the history saved on disk, and forgotten after two minutes at most.
- **If you make sensitive content a favorite**, it is not forgotten after two minutes, but it is still not saved: it disappears when you quit NotchLoft.

This detection relies on common patterns and can miss sensitive text. It does not check images or the text found in them, text captured from the screen, notes, or text you edit.

> [!WARNING]
> **Combined clips created with version 3.3.2 or earlier may contain sensitive text saved on disk.** NotchLoft now looks for them, using the same detection. It hides the ones it finds, name included, and you can’t copy or paste them until you’ve reviewed them. It never deletes them automatically: their text stays on disk until you delete the clip.
>
> To review them, click the menu bar icon, then **Sensitive multi-clips to review**. This line appears only if there are any. For each one, choose **Delete…** or, if it’s a false alarm, **Not sensitive…** to show it again.
>
> Detection can miss sensitive text or flag an ordinary clip, so also check your other combined clips in the library, under **Multi-clips**. Even after you delete a clip, your backups may still contain the old history. If you go back to version 3.3.2 or earlier, hidden clips become readable again.

Two more things to know:

- Removing a clip from NotchLoft doesn’t clear the macOS clipboard. You may still be able to paste it until you copy something else.
- A reminder can show the beginning of a clip, or its image, in a notification that macOS may keep in Notification Center.

### Network

The network request in NotchLoft’s source code is the update check:

- **When:** at launch, then every 24 hours while the app stays open, if **Behavior → Check for updates automatically** is on, as it is by default. You can also check manually.
- **Where:** GitHub’s public API, to read the latest version of this repository.
- **What it sends:** the version of NotchLoft you’re using and standard web request information. GitHub also sees your IP address. NotchLoft doesn’t add your clips or files to this request.

NotchLoft doesn’t install updates itself: the download opens in your browser. This section doesn’t cover connections made by macOS, your browser, or tools such as ffmpeg.

### What you can turn off

| To stop | Do this |
| --- | --- |
| Recording the clipboard history | Click **Pause** in the menu, or turn off **Tools → Clipboard**. This doesn’t stop the shelf |
| Watching the screenshots folder and saving screenshots copied to the clipboard | Turn off **Tools → Screenshot shelf** |
| Detecting text shortcuts | Turn off **Clipboard → Text shortcuts** |
| Recognizing text in copied images | Turn off **Clipboard → Recognize text in images (OCR)** |
| Accessing the Downloads folder | Remove the access in **System Settings → Privacy & Security → Files & Folders**. Turning off announcements only hides them |
| Checking for updates automatically | Turn off **Behavior → Check for updates automatically** |
| Hiding the macOS screenshot thumbnail | Turn off [Instant screenshots](#instant-screenshots) |

### Uninstalling

1. If you use them, turn off **Instant screenshots** and **Behavior → Launch at login**.
2. Quit NotchLoft and move it to the Trash. Its data stays on your Mac.
3. To erase that data too, delete these items from your Library folder:

   - `~/Library/Application Support/NotchLoft`: clipboard history, screenshots copied to the clipboard, and file tray;
   - `~/Library/Preferences/com.notchloft.app.plist`: settings and Pomodoro statistics;
   - `~/Library/Caches/com.notchloft.app` and `~/Library/HTTPStorages/com.notchloft.app`: files macOS may create for the update check.

macOS can keep preferences in memory. To clear them reliably, run `defaults delete com.notchloft.app` in Terminal after quitting NotchLoft.

These steps don’t remove the permissions listed in System Settings, notifications already received, your backups, or the screenshots and converted files saved in your own folders.

## Limitations

- **Not notarized by Apple:** macOS may block the [first launch](#first-launch), and may ask for permissions again after an update.
- **macOS only:** NotchLoft is currently available on macOS and doesn’t support iCloud sync.
- **Accessibility required** for automatic pasting and text shortcuts.
- **Some screenshots can’t reach the shelf:** those sent straight to an app such as Mail or Messages are neither saved as a file nor copied to the clipboard.
- **The shelf recognizes screenshots by file name:** the macOS default names in English, French, German, Spanish, and Italian, and those of CleanShot.

## License

NotchLoft is proprietary software, free for personal, non-commercial use. Its source code is public, but not open source: redistributing, modifying, or selling NotchLoft requires the author’s written permission. See the [license](LICENSE) (in French).
