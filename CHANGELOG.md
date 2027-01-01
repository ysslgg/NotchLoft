# Changelog

**English** · [Français](CHANGELOG.fr.md)

## 4.0 (not released yet)

### New

- **Two visual styles**: Premium Minimal and Liquid Glass, for the notch, the library, the menu, and the tutorial. Both follow the macOS settings for motion, transparency, and contrast.
- **AI agents**: see beside the notch when Claude Code or Codex is working, needs you, has finished, or has failed. A page lists every session. Optional; you connect and disconnect each agent from NotchLoft.
- **Usage limits**: see what’s left of your Claude and Codex limits, when they reset, and get alerts at 20%, 10%, 5%, and 0%. Off by default.
- **Clearing, your way**: clear the clipboard history, the screenshot shelf, or both. NotchLoft says what will go and what will stay before you confirm.
- New icons, clearer announcements, and a redesigned Pomodoro card.

### Changed

- A capture removed from the shelf stays removed after you reopen NotchLoft.
- The file tray keeps files from a disk that isn’t connected and shows them again when the disk is back.
- Drop a file anywhere on the visible notch, including while it shows an agent or the timer.

### Fixed

- If a saved file is damaged, NotchLoft keeps the readable items and sets the original aside instead of starting over.
- More types of keys, tokens, and passwords are recognized and masked.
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
- Test options are no longer part of the published app.

## Earlier versions

See the [releases on GitHub](https://github.com/ysslgg/NotchLoft/releases).
