<div align="center">

**English** · [Français](README.fr.md)

<img src="docs/banner.png" width="760" alt="Vela">

**Your clipboard, files, and everyday tools.<br>Right in your Mac’s notch.**

Hover over the notch to find your recent copies, your latest screenshots, and the files you set aside.<br>
Move the pointer away, and it’s just a notch again.

[![Latest macOS release](https://img.shields.io/badge/Download%20for%20macOS-343943?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/ysslgg/Vela/releases/latest)

[![Latest version](https://img.shields.io/github/v/release/ysslgg/Vela?label=version&color=343943)](https://github.com/ysslgg/Vela/releases/latest)
[![Total downloads](https://img.shields.io/github/downloads/ysslgg/Vela/total?label=downloads&color=343943)](https://github.com/ysslgg/Vela/releases)
![Requires macOS 14 or later](https://img.shields.io/badge/macOS-14%2B-343943)
![Runs on Apple silicon and Intel](https://img.shields.io/badge/Apple%20silicon%20%7C%20Intel-343943)

<img src="docs/clipboard.png" width="700" alt="Vela open below the notch: a search field, filters, and cards for a copied color, link, image, and text">

<sub>Vela is the new name of NotchLoft. <a href="#updating-from-notchloft">Updating keeps all your data</a>.</sub>

</div>

## At a glance

| Feature | What it gives you |
| --- | --- |
| **[Clipboard history](#clipboard-history)** | Everything you copy, as cards you can search, paste, and organize |
| **[Library](#library)** | The whole history in a window, with collections and filters |
| **[Shelf, tray, and converter](#screenshot-shelf)** | Screenshots and files to drag wherever you need them |
| **[Battery and system](#battery-and-system)** | Battery, charging speed, CPU, memory, and disk |
| **[Pomodoro timer](#pomodoro-timer)** | Focus sessions, breaks, and a record of your week |
| **[AI agents](#ai-agents)** | What Claude Code and Codex are doing, and what’s left of your Codex limits |
| **[Two looks, two icons](#make-it-yours)** | Premium Minimal or Liquid Glass, mixed as you like |
| **[Private](#privacy)** | No account, no analytics, and your clips stay on your Mac |

## Installation

> This guide covers Vela. If you download **NotchLoft 4.0.0**, follow the [installation guide for that version](https://github.com/ysslgg/Vela/blob/v4.0.0/README.md#installation).

**Requirements:** macOS 14 Sonoma or later, on Apple silicon or Intel. On a Mac without a notch, move the pointer to the top center of the screen: Vela draws one there, and hides it again when it has nothing to show.

1. Download [the latest published DMG](https://github.com/ysslgg/Vela/releases/latest).
2. Open it and drag **Vela** into **Applications**.
3. Open Vela. If macOS blocks it, see [First launch](#first-launch).
4. Follow the one-minute tutorial, then hover over the notch.

Already using NotchLoft? See [Updating from NotchLoft](#updating-from-notchloft).

Vela stays out of the Dock, except while one of its windows is open. To open its settings, click the Vela icon in the menu bar.

### First launch

Vela is not notarized: Apple has not run its automated malware checks on the app. Published versions have an ad hoc signature, which lets the app run but does not identify its developer.

macOS may therefore block Vela the first time you open it. Download it only from this repository, and open it only if you trust it. To allow Vela without changing anything for other apps:

1. Try to open Vela once, then close the warning.
2. Go to **System Settings → Privacy & Security** and scroll down to **Security**.
3. Next to the message about Vela, click **Open Anyway**, then confirm.

You don’t need to turn off Gatekeeper or any other macOS protection.

### Permissions

Grant only the permissions you need: the features that don’t rely on them keep working. To check the first five at any time, click the menu bar icon, then **Permissions**. Their names may vary slightly between macOS versions.

| Permission | What it’s for |
| --- | --- |
| **Accessibility** | Pasting directly into the current app, using text shortcuts, and measuring the free space in the menu bar for the Pomodoro timer. Without it, clicking a clip only copies it, and you press ⌘V yourself. |
| **Input Monitoring** | Noticing when you type a text shortcut such as `;hello`. |
| **Screen Recording** | Copying the text from an area of the screen that you select. |
| **Notifications** | Showing clip reminders, and usage limit alerts if you turn them on. |
| **Screenshots folder** (Desktop by default) | Showing your screenshots and screen recordings on the shelf. |
| **Downloads folder** | Announcing finished downloads. |

If Vela is missing from the Accessibility, Input Monitoring, or Screen Recording list, click the magnifying glass in its **Permissions** window to show the app in Finder, then drag it into the list. Some lists also have a **+** button.

An ad hoc signature changes with each version, so macOS may treat an update as a different app and ask for these permissions again.

## Features

### Clipboard history

Vela turns the text, links, code, colors, images, and files you copy into cards, with the time and the app they came from. [Some content is left out](#sensitive-content), and you can set your own limits.

- **Paste in one click** into the app you’re using, or drag the card where you want it. If you prefer, a click can just copy.
- **Search your history**, including app names and the text found in images.
- **See a larger preview** of any clip below the notch. Colors show their HEX, RGB, CMYK, and HSL values.
- **Stay organized** with favorites, collections, and filters by type or app.
- **Combine clips**: ⌘-click several cards, then paste them all at once.
- **Change the format** as you copy: plain text, UPPERCASE, lowercase, or Capitalized.
- **Create clips from more sources**: pick a color on screen, copy text from part of the screen, or write a quick note.
- **Set a reminder** for a clip, at a specific time or when you return to the app it came from.
- **Clean up** one clip at a time, or clear the whole history, with or without your favorites. Vela first tells you what will go and what will stay.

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

<img src="docs/shelf.png" width="640" alt="The screenshot shelf with today’s captures shown as cards">

- New captures fly into the notch, which opens briefly to show them.
- Click a capture to open it. Right-click to copy the image, show the file in Finder, or remove it from the shelf only.
- The trash button on a capture moves the file itself to the Trash, so it also leaves its original folder.
- The trash button at the top empties the shelf. Your screenshots stay in their folder; only the copies Vela made of screenshots copied to the clipboard go to the Trash.

Clearing the clipboard history leaves the shelf alone, and the other way around. To clear both at once, use **Clipboard → Clear history and shelf…**, which keeps your favorites.

#### Instant screenshots

Normally, macOS shows a floating thumbnail for a few seconds before saving a screenshot, so the shelf has to wait. Turn on **Instant screenshots** (menu bar icon → **Tools**) to skip the thumbnail and send each screenshot straight to the shelf.

> [!IMPORTANT]
> This option changes a macOS-wide setting. The thumbnail is hidden for all your screenshots, and can stay hidden after you quit or delete Vela.

The screenshot shelf must be enabled to turn on **Instant screenshots**. You can turn them off at any time, even when the shelf is disabled.

To restore the floating thumbnail, turn off this option or press ⇧⌘5 and select **Options → Show Floating Thumbnail**.

### File tray

Drag files or folders onto the notch to keep them at hand, then drag them out when you need them. The tray holds up to 30 items. It only stores their location: the files themselves are not copied or moved.

### File converter

Drop files on the notch, choose **Convert**, then pick a format. Hover over a format to see what it’s best for. The result is saved next to the original, or in Downloads if that folder is read-only. If the name is already taken, Vela picks another one.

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

With [ffmpeg](https://ffmpeg.org) installed (`brew install ffmpeg`), Vela can also create MP3, OGG, OPUS, WMA, AC3, MKV, AVI, WebM, WMV, FLV, MPEG-2, and WebP files. It also needs ffmpeg to read OGG, MKV, AVI, and WebM files.

</details>

### Battery and system

See your battery’s level, time remaining, health, and cycle count, along with CPU, memory, memory pressure, and disk usage. Choose which one to show large. CPU and memory have a live graph covering about 80 seconds.

<img src="docs/system.png" width="640" alt="Battery shown large, above CPU, memory, memory pressure, and disk tiles">

When your Mac is plugged in, Vela shows the charger’s wattage. While the battery charges, you also see the power going into it, in watts, and the charging speed, in percent per hour.

### Pomodoro timer

Focus for 25 minutes, then take a 5-minute break, with a 15-minute break every four sessions. You can change all these durations and turn the sound off.

<img src="docs/pomodoro.png" width="640" alt="The Pomodoro timer, ready to start a 25-minute focus session">

- **When a session ends**, a card offers the next step: start the break, take 5 more minutes, or skip the break. If you ignore it, it shrinks to a small **Ready** pill beside the notch, if the menu bar has room.
- **Sessions can start automatically**, after a 5-second countdown that you can stop with **Not now**.
- **Track your progress** with today’s minutes, your daily streak, and a chart of the last seven days.

During a session, the closed notch adapts to the space in your menu bar to keep its icons visible:

- **Room on both sides:** the current phase is on the left, the time on the right.
- **Room on one side:** both move to that side.
- **Not enough room:** the timer stays hidden but keeps running. Open the notch or the menu to see it.

Vela measures this space with the Accessibility permission. Without it, the timer may cover some icons.

### AI agents

See what [Claude Code](https://claude.com/product/claude-code) and [Codex](https://openai.com/codex/) are doing without switching windows. Everything here is optional, and off until you turn it on.

<img src="docs/agents.png" width="640" alt="The AI agents page: Claude Code is working, and Codex needs permission. The Codex card also shows its remaining limits and when they reset">

#### Activity

While an agent works, a small ring turns beside the closed notch. It changes shape when the agent needs your approval or an answer, when it finishes, and when it runs into an error. The **AI agents** page shows each session and how long it has been running or waiting. If your menu bar has no room, the indicator stays hidden.

To connect an agent, click the menu bar icon, then **AI agents → Claude Code** or **Codex → Connect**:

- **Claude Code:** Vela adds a small plugin in `~/.claude/skills/notchloft`. It doesn’t change your settings. Open a new session for it to take effect.
- **Codex:** Vela adds a plugin with Codex’s own `codex plugin` command, which lists it in `~/.codex/config.toml`. Restart Codex, then approve the `notchloft` plugin when it offers to review its hooks.

To disconnect, go back to the same place and click **Disconnect**. Vela removes its own files and leaves the rest as it is. **Repair** appears if some of its files are missing or have changed.

#### Usage limits

Vela can show how much of your Codex limits you have left, and when they reset. Codex doesn’t need to be connected or running.

- Turn on **ChatGPT quota (Codex)** in **AI agents**. You need Codex on your Mac, signed in with your ChatGPT subscription.
- Vela shows the periods Codex returns, whatever they are. If a figure is missing or out of date, it says so instead of guessing.
- OpenAI doesn’t confirm how this limit is shared with the rest of ChatGPT, so Vela presents it as a Codex limit only.
- It can refresh every 15, 30, or 60 minutes, and alert you at 20%, 10%, 5%, and 0% left, in the notch or with a macOS notification. Each level is announced once per period.
- Vela doesn’t show Claude limits. Following Claude Code’s activity works without them.

OpenAI’s own usage page is always the reference. You can open it from the **AI agents** page.

### Notch announcements

The notch expands briefly when:

- a download finishes, with a button to show the file;
- a disk is connected, with a button to eject it;
- your Mac starts charging, switches to battery, reaches the charge level you chose, or runs low;
- headphones connect, with their battery level when macOS provides it;
- Caps Lock is turned on or off;
- your connection drops or is restored;
- a Pomodoro session ends;
- one of your Codex limits is running low, if you turned on these alerts.

Hover over an announcement to keep it on screen. In full-screen apps, only low battery and Pomodoro announcements appear; usage limit alerts wait until you leave full screen. You can turn off each type separately.

### Make it yours

Vela starts in **Premium Minimal**, with matte surfaces and fine lines, as in most pictures on this page. If you prefer translucent controls and subtle highlights, switch to **Liquid Glass** in **Opening & appearance**. Both follow the macOS settings to reduce motion, reduce transparency, and increase contrast.

<img src="docs/styles.png" width="640" alt="The same Battery &amp; system page in both styles: Premium Minimal on top, Liquid Glass below">

The icon is a separate choice, in **Opening & appearance → Vela icon**:

<table>
<tr>
<td align="center"><img src="docs/icon-premium-minimal.png" width="128" alt="Black icon with a silver V"><br><strong>Premium Minimal</strong><br><sub>Default</sub></td>
<td align="center"><img src="docs/icon-liquid-glass.png" width="128" alt="Light, translucent icon with a glass V"><br><strong>Liquid Glass</strong></td>
</tr>
</table>

It changes right away in Vela’s windows, and in the Dock while one of them is open. Finder always shows the black icon: changing it there would break the app’s signature.

From the menu bar icon, you can also choose which tools to use, the page shown when the notch opens, the card size, the selection color, animations, haptic feedback, and whether Vela opens at login. The interface is in English by default. To switch to French, go to **Opening & appearance → Language**.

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
<summary><strong>Files</strong>: tray, converter</summary>

<div align="center">
<br>

<img src="docs/files.png" width="640" alt="The file tray holding a PDF, two images, and a text file">

<sub>File tray</sub>

<img src="docs/converter.png" width="640" alt="The file converter with a PNG image loaded and the available output formats">

<sub>File converter</sub>

</div>
</details>

<details>
<summary><strong>Announcements</strong>: charging</summary>

<div align="center">
<br>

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

Vela doesn’t require an account, and its source code includes no analytics service. Text recognition and file conversions run on your Mac.

### What it stores

Vela keeps its data in `~/Library/Application Support/NotchLoft`:

- your clipboard history, with the date and source app of each clip, the text found in images, and the names and reminders you add. For copied files, only their location is saved;
- up to 30 images copied to the clipboard that the shelf recognized as screenshots. These can also be in the history: removing one copy doesn’t remove the other;
- the location of the files in the tray, and of the captures you removed from the shelf;
- if you follow your usage limits: percentages, periods, reset times, and the alerts already shown. No account, email address, or raw answer;
- if you connect an agent: the small helper it runs and, for Codex, a private copy of your `config.toml` from before the change. Vela deletes that copy when you disconnect.

Agent activity stays in memory: Vela receives the type of event, its time, and a session number that it replaces with its own. It never receives your messages, code, commands, or file names. If its history or file list is damaged, Vela keeps what it can read and sets the original aside next to it, in a file whose name ends in `-unreadable.json`.

Settings and Pomodoro statistics are in the app’s macOS preferences. Vela does not encrypt this data itself.

### Sensitive content

Vela tries to keep sensitive content out of your saved history. This is a safeguard, not a guarantee.

- **Content marked as confidential** by the app you copy from, as many password managers do, is not recorded.
- **Copied text that looks sensitive**, such as a card number, IBAN, API key, or password, is masked on its card and left out of the history saved on disk. Vela forgets it after two minutes.
- **A combined clip that contains an item detected as sensitive** is treated as sensitive too. It is masked, not added to your favorites automatically, left out of the history saved on disk, and forgotten after two minutes at most.
- **If you make sensitive content a favorite**, it is not forgotten after two minutes, but it is still not saved: it disappears when you quit Vela.

This detection relies on common patterns and can miss sensitive text. It does not check images or the text found in them, text captured from the screen, notes, or text you edit.

> [!WARNING]
> **Combined clips created with version 3.3.2 or earlier may contain sensitive text saved on disk.** Vela now looks for them, using the same detection. It hides the ones it finds, name included, and you can’t copy or paste them until you’ve reviewed them. It never deletes them automatically: their text stays on disk until you delete the clip.
>
> To review them, click the menu bar icon, then **Sensitive multi-clips to review**. This line appears only if there are any. For each one, choose **Delete…** or, if it’s a false alarm, **Not sensitive…** to show it again.
>
> Detection can miss sensitive text or flag an ordinary clip, so also check your other combined clips in the library, under **Multi-clips**. Even after you delete a clip, your backups may still contain the old history. If you go back to version 3.3.2 or earlier, hidden clips become readable again.

Two more things to know:

- Removing a clip from Vela doesn’t clear the macOS clipboard. You may still be able to paste it until you copy something else.
- A reminder can show the beginning of a clip, or its image, in a notification that macOS may keep in Notification Center.

### Network

The only network request Vela makes itself is the update check:

- **When:** at launch, then every 24 hours while the app stays open, if **Behavior → Check for updates automatically** is on, as it is by default. You can also check manually.
- **Where:** GitHub’s public API, to read the latest version of this repository.
- **What it sends:** the version of Vela you’re using and standard web request information. GitHub also sees your IP address. Vela doesn’t add your clips or files to this request.

Vela doesn’t install updates itself: the download opens in your browser.

**If you follow your Codex limits**, Vela briefly opens OpenAI’s official Codex program each time it refreshes them. Codex uses its own sign-in and contacts OpenAI over the Internet, as it does when you use it yourself. Vela first checks that the program is signed by OpenAI, asks only for your limits, and closes it. It never reads your passwords, cookies, tokens, or Keychain, starts no conversation, and uses none of your limits on purpose. Codex may keep its own logs.

This section doesn’t cover connections made by macOS, your browser, or tools such as ffmpeg.

### What you can turn off

| To stop | Do this |
| --- | --- |
| Recording the clipboard history | Click **Pause capture** in the menu. The shelf then stops keeping screenshots copied to the clipboard too, but still shows the ones in your screenshots folder. You can also turn off **Tools → Clipboard**, which doesn’t change the shelf |
| Watching the screenshots folder and saving screenshots copied to the clipboard | Turn off **Tools → Screenshot shelf** |
| Detecting text shortcuts | Turn off **Clipboard → Text shortcuts** |
| Recognizing text in copied images | Turn off **Clipboard → Recognize text in images (OCR)** |
| Accessing the Downloads folder | Remove the access in **System Settings → Privacy & Security → Files & Folders**. Turning off announcements only hides them |
| Following an agent’s activity | Turn off **AI agents → Follow activity**, or disconnect the agent |
| Opening Codex to read your limits | Turn off **AI agents → ChatGPT quota (Codex)**. To erase the saved figures, click **Erase saved quota data** first |
| Checking for updates automatically | Turn off **Behavior → Check for updates automatically** |
| Hiding the macOS screenshot thumbnail | Turn off [Instant screenshots](#instant-screenshots) |

### Uninstalling

1. If you use them, turn off **Instant screenshots** and **Behavior → Launch at login**, and disconnect your agents in **AI agents**. Otherwise, their plugin stays in place, without effect.
2. Quit Vela and move it to the Trash. Its data stays on your Mac.
3. To erase that data too, delete these items from your Library folder:

   - `~/Library/Application Support/NotchLoft`: clipboard history, screenshots copied to the clipboard, file tray, and usage limits;
   - `~/Library/Preferences/com.notchloft.app.plist`: settings and Pomodoro statistics;
   - `~/Library/Caches/com.notchloft.app` and `~/Library/HTTPStorages/com.notchloft.app`: files macOS may create for the update check.

macOS can keep preferences in memory. To clear them reliably, run `defaults delete com.notchloft.app` in Terminal after quitting Vela.

These steps don’t remove the permissions listed in System Settings, notifications already received, your backups, or the screenshots and converted files saved in your own folders.

## Updating from NotchLoft

Vela is NotchLoft with a new name and a new icon. Quit NotchLoft, open `Vela.dmg`, drag **Vela** into **Applications**, and choose **Replace**. You don’t need to remove NotchLoft first.

Behind the scenes, the app file is still called `NotchLoft.app`, and its data stays in the `NotchLoft` folder. That’s how Vela takes the place of the old version and finds everything again. It keeps your history, favorites, collections, reminders, shortcuts, files, statistics, and settings. Nothing needs converting, and the agents you connected with 4.0.0 stay connected.

- macOS may ask for its permissions again, as after every update. They may still be listed under NotchLoft.
- If you’re coming from 3.3.3 or earlier, the look is new, in the **Premium Minimal** style, and everything about AI agents is off. You can change both in the menu.

Before updating, you can copy `~/Library/Application Support/NotchLoft` somewhere safe. To go back, quit Vela and reinstall [version 4.0.0](https://github.com/ysslgg/Vela/releases/tag/v4.0.0) or [3.3.3](https://github.com/ysslgg/Vela/releases/tag/v3.3.3): both read the same files and ignore what they don’t know. Before going back to 3.3.3, disconnect your agents, since it can’t do it.

## Limitations

- **Not notarized by Apple:** macOS may block the [first launch](#first-launch), and may ask for permissions again after an update.
- **macOS only:** Vela is currently available on macOS and doesn’t support iCloud sync.
- **Accessibility required** for automatic pasting and text shortcuts.
- **AI agents:** only Claude Code and Codex. Sessions that were already open when you connected, or that run on another computer, may not appear. An agent that is stopped abruptly can stay marked as active for a while.
- **Usage limits are for Codex only, and depend on OpenAI:** a change to Codex can make them unavailable until Vela is updated.
- **Some screenshots can’t reach the shelf:** those sent straight to an app such as Mail or Messages are neither saved as a file nor copied to the clipboard.
- **The shelf recognizes screenshots by file name:** the macOS default names in English, French, German, Spanish, and Italian, and those of CleanShot.

## License

Vela is proprietary software, free for personal, non-commercial use. Its source code is public, but not open source: redistributing, modifying, or selling Vela requires the author’s written permission. See the [license](LICENSE) (in French).
