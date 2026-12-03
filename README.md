# Topdeck for macOS

Topdeck 1.2 is a standalone Mac camera-notch and menu bar app. Move Topdeck.app
to Applications before connecting agent projects or turning on Open at Login.
The app requires macOS 14 or later. On-device Assistant uses Apple Intelligence
on macOS 26 or later.

## Shortcuts

| Shortcut | Action |
| --- | --- |
| Control + Option + J | Open or collapse Topdeck |
| Control + Option + D | Hold to speak, or toggle if selected in Settings |
| Control + Option + 4 | Select an area or window to capture |
| Command + 1 through 9 | Select a visible tab in order while the panel has focus |
| Escape | Collapse the panel |

The black strip sits against the top edge on either side of the camera. Hover to preview Home. Click the left side to open Home, or click the right side for media, a running timer, dictation, or an agent request. Click the top strip or press Escape to collapse it. Topdeck uses the built-in camera display when available and centers on the active display otherwise. The menu bar icon also opens the panel. The ellipsis at the bottom right opens every page, appearance settings and the tab editor.

## Features and setup

- **Home** puts playback, focus or recent agent activity, weather, and the next
  event in a row beneath the camera. On narrow displays the widgets wrap.
  Start a timer right on Home. Click a widget or a tab for the full controls.
- **Calendar** and **Reminders** connect separately to their Apple apps. **Weather**
  remembers your selected city and shows a four-day Open-Meteo forecast.
  **Focus** includes a countdown, local tasks and Keep Mac Awake.
- **Files** accepts drops onto the shelf or collapsed notch. Use the row buttons
  to reveal in Finder, send via AirDrop, or remove the reference. Captures are
  saved to Pictures/Topdeck and added to the shelf. Grant Screen Recording if
  requested and reopen the app if macOS asks you to.
- **Clipboard** captures supported text, images, and file references while
  Topdeck is running. It respects standard concealed and transient pasteboard
  markers. The history is in memory. You can clear or pause it from Topdeck.
- **Media** connects to Music, Spotify, or the active tab in Brave. Click
  Connect while the desired player is open. Brave needs Allow JavaScript from
  Apple Events in its View → Developer menu. The connection stays with that
  tab. Playback controls include seeking on supported media, choosing an audio
  output, and adjusting volume on outputs that allow it. Lyrics can come from
  the Music library. Turn on LRCLIB lookup in Lyrics to request plain or timed
  lyrics using the track title, artist, album, and duration.
- **Voice** records only when you start dictation. Allow Microphone and Speech
  Recognition. The recognizer needs an on-device model for the selected language.
  Copy completed text, edit it, or use it as an Assistant prompt. Assistant uses
  the Apple Intelligence model and can read answers aloud. Optional shortcut
  insertion uses Accessibility to insert the finished text in the original
  focused field. The transcript stays available in Voice.
- **Interview** can transcribe audio playing on the Mac after you click Start
  listening and grant Speech Recognition and system audio recording access.
  Leaving the page or closing the notch stops capture. You can also type or
  paste a question. Suggest talking points uses Apple Intelligence. When the
  model is unavailable, Make practice outline provides offline answer structures. The
  transcript and suggestions last for the current app session.
- **Notes** saves searchable notes in the local Topdeck application support folder.
- **Notifications** can display up to 100 recent items from Notification Center
  after you enable it and grant Full Disk Access. Use its search and source
  filter to find an item. The reader opens the macOS database read-only.
  **Activity** shows Topdeck's own events.
- **Agents** can receive project-level Codex and Claude Code CLI events. Choose
  Connect Project for the relevant client and select its project root. Topdeck
  adds hooks to that project's .codex/hooks.json or .claude/settings.local.json
  and preserves unrelated settings. Restart the CLI session. In Codex, use
  /hooks to review and trust the entries. Each permission decision applies to
  that request. If Topdeck is closed, paused, or does not answer before the hook
  expires, the client falls back to its usual approval flow. If you move the
  app, reconnect the project to update the hook path.
- **Settings** includes Keep Mac Awake, Open at Login, shortcut feedback, and
  keyboard sounds. Shortcut feedback and keyboard sounds require Input Monitoring.
  The basic Control + Option shortcuts use global hotkey registration.
  **Appearance** offers four color themes and three card finishes. In **Tabs**,
  add, remove, or reorder pages. Home stays first.

Topdeck runs independently of Glance. This release has no iPhone companion.
Agent hooks cover Codex and Claude Code projects explicitly connected to Topdeck.

## Build and test

Use Xcode with the macOS 26 SDK or later. Topdeck has no third-party build
dependencies.

```sh
./build.sh
./dist/Topdeck.app/Contents/MacOS/Topdeck --self-test
```

The build targets the current Mac's architecture and signs the output locally.
Run the self-test from an interactive Mac desktop session. It uses a named test
pasteboard and temporary fixture data.
