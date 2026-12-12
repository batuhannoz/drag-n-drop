# Raf

Raf is a small, focused menu bar app for macOS. When you move the mouse to the
top center of the screen, a Dynamic Island style black island opens by merging
with the menu bar. You can drag-and-drop files and folders onto the island and
quickly act on the items you hover over.

This app was built with [opencode](https://opencode.ai) and the
DeepSeek V4.1 Flash model.

## Showcase

![Open shelf](docs/assets/raf-open.png)

## Features

- **Instant Dynamic Island opening:** The moment the mouse reaches the top
  center, the island starts growing without delay. When the mouse leaves, it
  quickly shrinks and closes with the same spring effect.
- **Drag and drop:** Drop multiple files or folders onto the shelf at once. The
  shelf contents are preserved across app restarts.
- **Row quick actions:** When you hover an item, **Copy**, **Cut**, and
  **Remove from shelf** buttons appear.
- **Paste from clipboard:** The **Paste** button at the top adds file URLs from
  the clipboard to the shelf.
- **Post-add keep-alive:** After a new item is added, the shelf stays open about
  1 second even if the mouse leaves immediately, then closes.
- **Drag out:** Drag shelf items to Finder or other apps to copy them.
- **Finder integration:** Double-click a row to open it; right-click menu to
  reveal it in Finder.
- **Menu bar:** Left-click the tray icon to open/close the shelf, right-click to
  add files, copy all, clear, get help, or quit.
- **Languages:** English by default. Switch to Turkish anytime from the
  Language submenu in the menu bar icon's menu; the choice is remembered.

Raf never copies, moves, or deletes your files. It only stores references.
**Cut** puts the path on the clipboard and removes it from the shelf; the file
stays where it is on disk.

## Download

Download `Raf.dmg` from the
[latest release](https://github.com/batuhannoz/drag-n-drop/releases/latest),
open it, and drag Raf.app onto the Applications folder. If macOS blocks the
first launch, right-click Raf.app in Applications and choose **Open**.

## Requirements

- macOS 14 (Sonoma) or later
- Xcode 16 or a newer toolchain (Swift 6)

## Build and run

```sh
./build.sh          # release build, produces build/Raf.app
open build/Raf.app  # launches the app
```

Build and run with one command:

```sh
./run.sh
```

Create the styled `Raf.dmg` installer (requires `create-dmg`, e.g. `brew install create-dmg`):

```sh
./build-dmg.sh
```

On first launch the app briefly shows the shelf. The tray icon stays in the
menu bar while the app is running. To quit, right-click the icon and choose
**Quit Raf**.

Run the tests with:

```sh
swift test
```

## Project structure

```
Sources/Raf/
├── App/          App entry point and AppDelegate
├── Shelf/        Panel, controller, data model, and file model
├── Support/      Panel sizing rules
└── Views/        SwiftUI UI components
Tools/            Helper scripts for generating the app icon and DMG background
Tests/RafTests/   Unit tests for layout calculations
```

Regenerate the app icon or DMG background with:

```sh
swift Tools/GenerateAppIcon.swift
swift Tools/GenerateDMGBackground.swift
```

## Technical notes

- Mouse position is polled with `NSEvent.mouseLocation`, which needs no screen
  recording permission. No accessibility or input monitoring permission is
  required.
- The panel runs as a `nonactivatingPanel`: opening the shelf does not steal
  focus from the frontmost app. A custom `NSHostingView` is used so the panel
  can also receive the first click.
- The island is attached to the top edge of the screen. The top corners are
  square; only the bottom corners are rounded. The top inset is computed from
  the menu bar and notch height so it reads as one piece with the black top
  region.
- The clipboard is read only when you press a button; there is no background
  clipboard polling.
- The island is always dark: opaque black background, thin white border, SF
  Symbols icons. No shadow or transparency effects.
- When closing, the island does not shrink to a point. It settles to the same
  size and position as the physical notch at the top of the screen. On displays
  without a notch it becomes a short horizontal bar. Opening expands this area
  downward and outward into the full shelf. Animations use the SwiftUI spring
  effect.
