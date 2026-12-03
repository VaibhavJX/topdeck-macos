# Topdeck progress report

**Prepared:** December 4, 2026  
**Project:** Topdeck, a personal macOS companion app based on the Glance workflows shown in the two screen recordings  
**Status:** Ongoing. The latest source changes pass Swift type checking. They have not yet been packaged into a new release or verified in the live Mac interface.

## Summary

Topdeck is an independent macOS app built around the user’s request to recreate the features and notch experience demonstrated in the supplied Glance recordings. The recordings were reviewed and used to map the Home editor, tab bar, Murmure dictation history, teleprompter, appearance controls, companion faces, sound settings, and light and arrival effects.

The existing packaged app is version 1.2, created November 24. New work for the recorded features is present in the editable source tree, including appearance settings, notch effects, rain alerts, and changes to the page navigation. That newer source passes a Swift compiler type check, but it has not been built into a replacement app or tested through the live interface. The packaged app and ZIP files therefore do not contain the latest source changes.

The work has been guided by the four principles in the supplied project instructions and the [Karpathy-inspired guidelines repository](https://github.com/multica-ai/andrej-karpathy-skills). The repository describes a single Claude Code guidelines file and related editor rules. Its emphasis on focused changes and verifiable outcomes matches the guidance already supplied for this project.

## What has been done

### Reference review and product direction

- Inspected the installed Glance app and reviewed both supplied screen recordings.
- Mapped the demonstrated workflows and controls, including Home customization, saved dictations, clipboard cards, tab editing, the movable Dynamic Island, appearance options, agent faces, keyboard and cue sounds, and animated lights.
- Continued Topdeck as a personal, independently implemented Mac app. The current app uses its own name, artwork, and SwiftUI/AppKit implementation.

### Existing Topdeck foundation

The version 1.2 source and packaged app already include a camera-notch and menu-bar shell, collapsed and expanded views, keyboard shortcuts, and local preferences. Other existing app areas include Home widgets, calendar, reminders, weather, timers and focus tasks, file shelf, clipboard, media controls and lyrics, dictation, assistant, interview tools, notes, notification history, agent project hooks, and activity.

The existing source also includes local file and clipboard handling, persisted notes and user preferences, opt-in system access for selected features, and project-level agent approval hooks. The current app does not reproduce Glance’s private services or use its proprietary implementation.

### Features added or extended for the recordings

- **Home editor:** scene presets and per-widget variants for music, centre, weather, and calendar, plus a selectable Home backdrop.
- **Tab bar:** a dedicated edit mode, left and right reorder controls, a Store entry, a visible tab count, and support for up to nine visible pages.
- **Murmure:** saved local dictation passages with search, copy, deletion, and a path back to dictation controls.
- **Teleprompter:** a local script editor, paste and clear actions, word and reading-time counts, heading detection, playback, seek, speed, text size, and a reading view.
- **Appearance preferences:** controls for notch, Dynamic Island, or automatic placement, island positioning, four card looks, companion faces, seven halo styles, four state motions, and arrival animations.
- **Light and event effects:** configurable halo width and thickness, optional wallpaper matching, screen-edge effects, audio and progress treatments, arrival cards, clipboard and file feedback, battery previews, rain alerts, timer gauges, and a microphone light.
- **Settings window:** a separate preferences window with sections for general preferences, appearance, tab Store, sounds, notifications, shortcuts, integrations, Murmure, keyboard, voice, permissions, privacy, and diagnostics.
- **Additional connections:** rain onset handling based on forecast data, optional system audio spectrum measurement, optional monitoring of screenshot and Downloads folders, and a basic interactive agent chat entry point.

The latest implementation edits are concentrated in work/Topdeck/Sources/Topdeck. New code includes AppearanceStudio.swift; related changes are in DeckView.swift, Notch.swift, Feedback.swift, Studio.swift, StudioController.swift, StudioWindow.swift, Today.swift, and Topdeck.swift.

## Verification completed

- Swift type checking completed successfully for the current source tree, targeting Apple Silicon and macOS 14 or later.
- The currently available app and release/source ZIP timestamps are November 24. They are the earlier version 1.2 package, not a build from the latest source.

## Work still open

1. Build a new app from the current source and update the version metadata and release packages.
2. Open that build in the Mac interface and exercise the recorded navigation, editor, settings, island positioning, and representative appearance controls.
3. Verify the optional system integrations on the Mac. System audio capture, dictation, folder monitoring, and other protected features depend on user-granted macOS access. Those permissions have not been granted or validated as part of the latest source work.
4. Update the README and verify that the app bundle and source archive match the same release.

Until those steps are completed, the newest recording-based work should be treated as implemented in source and type-checked, but not yet release-verified.

## Current files

- Editable project source: work/Topdeck/
- Existing app package: outputs/Topdeck.app
- Existing macOS archive: outputs/Topdeck-macOS.zip
- Existing source archive: outputs/Topdeck-source.zip
- This report: outputs/Topdeck-progress-report.md
