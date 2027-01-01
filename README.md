<div align="center">

**English** · [Français](README.fr.md)

<picture>
<source media="(prefers-color-scheme: dark)" srcset="docs/hero-dark.png">
<img src="docs/hero.png" width="860" alt="Vela: the notch of a Mac, opened to show recent copies as cards">
</picture>

### Your clipboard, files, and everyday tools.<br>Right in your Mac’s notch.

Hover over the notch to find what you copied, captured, or set aside.<br>
Move the pointer away, and it’s just a notch again.

[![Download for macOS](https://img.shields.io/badge/Download%20for%20macOS-343943?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/ysslgg/Vela/releases/latest)

[![Latest version](https://img.shields.io/github/v/release/ysslgg/Vela?label=version&color=343943)](https://github.com/ysslgg/Vela/releases/latest)
![Requires macOS 14 or later](https://img.shields.io/badge/macOS-14%2B-343943)
![Runs on Apple silicon and Intel](https://img.shields.io/badge/Apple%20silicon%20%7C%20Intel-343943)

<sub>Free for personal use · No account · Works on Macs without a notch too</sub>

</div>

> [!NOTE]
> **Vela is the new name of NotchLoft**, and [updating](#updating-from-notchloft) will keep all your data. Until the first release under the new name, the download is **NotchLoft 4.0.0**: the same app, with the old name and icon. [Guide for 4.0.0](https://github.com/ysslgg/Vela/blob/v4.0.0/README.md)

## What it does

**Copied something an hour ago?** Press **⌃⌘V** in any app, type a word, and press Return to paste it. Vela keeps your text, links, images, colors, and files, and can even [find the text inside an image](docs/guide.md#clipboard-history).

<table>
<tr>
<td width="50%" valign="top">
<h4><a href="docs/guide.md#screenshot-shelf">Screenshots, ready to drag</a></h4>
<p>Your latest captures wait in the notch. Drag one into a message and carry on.</p>
<img src="docs/shelf.png" alt="The screenshot shelf with today’s captures shown as cards">
</td>
<td width="50%" valign="top">
<h4><a href="docs/guide.md#file-tray">A place to set files down</a></h4>
<p>Drop files on the notch, switch apps, then drag them out together.</p>
<img src="docs/files.png" alt="The file tray holding a PDF, two images, and a text file">
</td>
</tr>
<tr>
<td width="50%" valign="top">
<h4><a href="docs/guide.md#ai-agents">Your AI agents at a glance</a></h4>
<p>See when Claude Code or Codex is working, needs you, or has finished.</p>
<img src="docs/agents.png" alt="The AI agents page: Claude Code is working, and Codex needs permission">
</td>
<td width="50%" valign="top">
<h4><a href="docs/guide.md#battery-and-system">Your Mac’s vital signs</a></h4>
<p>Battery, charging speed, CPU, memory, and disk, one hover away.</p>
<img src="docs/system.png" alt="Battery shown large, above CPU, memory, memory pressure, and disk tiles">
</td>
</tr>
</table>

There’s also a [file converter](docs/guide.md#file-converter), a [Pomodoro timer](docs/guide.md#pomodoro-timer), a [library](docs/guide.md#library) for your whole history, and [brief announcements](docs/guide.md#notch-announcements) when a download finishes or your battery runs low. You can turn off what you don’t use.

**[Read the full guide →](docs/guide.md)**

## Two looks, two icons

Pick **Premium Minimal** or **Liquid Glass** for the interface, and either icon to go with it.

<table>
<tr>
<td align="center"><img src="docs/icon-premium-minimal.png" width="128" alt="Black icon with a silver V"><br><strong>Premium&nbsp;Minimal</strong></td>
<td align="center"><img src="docs/icon-liquid-glass.png" width="128" alt="Light, translucent icon with a glass V"><br><strong>Liquid Glass</strong></td>
</tr>
</table>

## Installation

You need macOS 14 Sonoma or later, on Apple silicon or Intel.

1. Download the DMG from the [latest release](https://github.com/ysslgg/Vela/releases/latest).
2. Open it and drag **Vela** (**NotchLoft** in 4.0.0) into **Applications**.
3. Open Vela. If macOS blocks it, see [First launch](#first-launch).
4. Follow the one-minute tutorial, then hover over the notch.

Vela’s settings are in the menu bar: look for its icon. It asks only for the [permissions](docs/guide.md#permissions) your features need.

### First launch

Vela is not notarized: Apple has not run its automated malware checks on the app. Published versions have an ad hoc signature, which lets the app run but does not identify its developer.

macOS may therefore block Vela the first time you open it. Download it only from this repository, and open it only if you trust it. To allow Vela without changing anything for other apps:

1. Try to open Vela once, then close the warning.
2. Go to **System Settings → Privacy & Security** and scroll down to **Security**.
3. Next to the message about Vela, click **Open Anyway**, then confirm.

You don’t need to turn off Gatekeeper or any other macOS protection.

## Updating from NotchLoft

Vela is NotchLoft with a new name and a new icon. To macOS, they are two different apps, so Vela takes over by itself:

1. Open `Vela.dmg` and drag **Vela** into **Applications**.
2. Open Vela. It quits NotchLoft, then picks up your history, favorites, collections, reminders, shortcuts, files, statistics, and settings.
3. Vela offers to move the NotchLoft app to the Trash. Your data stays.

- macOS asks for its permissions again, this time for Vela. If NotchLoft opened at login, turn on **Behavior → Launch at login** again in Vela.
- The agents you connected with 4.0.0 stay connected.
- If you’re coming from 3.3.3 or earlier, the look is new, in the **Premium Minimal** style, and everything about AI agents is off. You can change both in the menu.

Your data moves to `~/Library/Application Support/Vela Notch`, and a link stays in place of the old `NotchLoft` folder. Before updating, you can copy that folder somewhere safe. To go back, quit Vela and open [NotchLoft 4.0.0](https://github.com/ysslgg/Vela/releases/tag/v4.0.0) or [3.3.3](https://github.com/ysslgg/Vela/releases/tag/v3.3.3): thanks to the link, both find the same history. Only the settings you changed in Vela won’t follow. Before going back to 3.3.3, disconnect your agents, since it can’t do it.

## Privacy

Your history stays on your Mac. Vela needs no account and includes no analytics. The only request it makes itself is a check for updates on GitHub, which you can turn off.

It tries to leave passwords, card numbers, and keys out of your saved history, but this detection can miss some. The guide explains [what is stored](docs/guide.md#what-it-stores), [how sensitive content is handled](docs/guide.md#sensitive-content), and [what goes over the network](docs/guide.md#network).

## License

Vela is proprietary software, free for personal, non-commercial use. Its source code is public, but not open source: redistributing, modifying, or selling Vela requires the author’s written permission. See the [license](LICENSE) (in French).

---

[Full guide](docs/guide.md) · [Changelog](CHANGELOG.md) · [Limitations](docs/guide.md#limitations)
