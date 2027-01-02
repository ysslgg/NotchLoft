# Changelog

**English** · [Français](CHANGELOG.fr.md)

## 4.1.3 (January 2, 2027)

### Fixes

- Clearing the history now also erases an old history that Vela couldn’t read, along with its images. If no clips were showing, Vela said “Nothing to clear” and those files stayed on disk. The question now tells you before anything is erased.

## 4.1.2 (January 2, 2027)

### Fixes

- Sensitive content you remove from your favorites is now forgotten within two minutes. It used to stay until you quit Vela.
- The two minutes now keep running while your Mac sleeps. Sleep used to pause them, so a copied password could stay longer.

In both cases, the content stayed masked and was never saved to the history on disk.

## 4.1.1 (January 2, 2027)

### New

- **Claude limits**: see what’s left and when they reset, with the same alerts as for Codex. Turn them on in **AI agents → Claude quota**, with Claude Code signed in with your subscription. Off by default.

### Fixes

- The menu bar icon finally shows the Vela V: 4.1.0 still displayed the old logo.
- The update badge moves to the bottom right of the icon, so it doesn’t cover the V.

## 4.1.0 (January 2, 2027)

**NotchLoft is now called Vela.** Same app, same data: open it once, and it takes over from NotchLoft.

### New

- **A new name and a new icon**, in the app, the menu bar, Finder, the permission requests, and the disk image.
- **A choice of two icons**, Premium Minimal or Liquid Glass, in **Opening & appearance → Vela icon**. It doesn’t depend on the visual style. Finder always shows Premium Minimal.

### Good to know

- To macOS, `Vela.app` is a new app. The first time it opens, it quits NotchLoft, picks up its data and settings, and offers to move the old app to the Trash.
- macOS asks for its permissions again, for Vela. If NotchLoft opened at login, turn that on again.
- Your data moves to `~/Library/Application Support/Vela Notch`. A link stays at the old location, so NotchLoft 4.0.0 still finds it if you go back.
- Agents connected with 4.0.0 stay connected.

## 4.0.0 (January 1, 2027)

### New

- **Two visual styles**: Premium Minimal and Liquid Glass, for the notch, the library, the menu, and the tutorial. Both follow the macOS settings for motion, transparency, and contrast.
- **AI agents**: see beside the notch when Claude Code or Codex is working, needs you, has finished, or has failed. A page lists every session. Optional; you connect and disconnect each agent from NotchLoft.
- **Codex limits**: see what’s left, when they reset, and get alerts at 20%, 10%, 5%, and 0%. Off by default.
- **Clearing, your way**: clear the clipboard history, the screenshot shelf, or both. NotchLoft says what will go and what will stay before you confirm.
- New icons, clearer announcements, and a redesigned Pomodoro card.

### Changed

- A capture removed from the shelf stays removed after you reopen NotchLoft.
- The file tray keeps files from a disk that isn’t connected and shows them again when the disk is back.
- Drop a file anywhere on the visible notch, including while it shows an agent or the timer.

### Fixed

- If a saved file is damaged, NotchLoft keeps the readable items and sets the original aside instead of starting over.
- More types of keys, tokens, and passwords are recognized and masked.
- Clicks beside the notch reach the app underneath, even while the notch stays open on its own to show something.
- Copying a large image no longer makes the notch stutter.
- Two screenshots copied within the same second are both kept.
- Converting a CSV or TSV file to another table keeps the order of the columns and the values as written.
- “Connection restored” only appears if the outage was announced, and an announcement no longer stays on screen with VoiceOver.
- **Pause** now also stops the shelf from keeping screenshots copied to the clipboard.
- Copying a screen recording from the shelf copies the file.
- Canceling a reminder no longer asks for permission, and **This evening** and **Tomorrow morning** keep the right time when the clocks change.
- The Pomodoro statistics follow a change of time zone.
- A conversion stops when you quit NotchLoft.
- The settings panel stays within small screens.
- NotchLoft only opens GitHub links for updates.

### Under the hood

- No remaining compiler warnings with Swift’s strict concurrency checks.
- Captures are read and converted in the background.
- The published app no longer contains test options or the folder paths of the Mac that built it.

## Earlier versions

See the [releases on GitHub](https://github.com/ysslgg/Vela/releases).
