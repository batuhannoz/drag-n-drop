# Raf

Raf is a small, focused menu bar app for macOS. When you move the mouse to the
top center of the screen, a Dynamic Island style black island opens by merging
with the menu bar. You can drag-and-drop files and folders onto the island and
quickly act on the items you hover over.

This app was built with [opencode](https://opencode.ai) and the
DeepSeek V4.1 Flash model.

## Showcase

![Sleeping island cat](docs/assets/raf-cat-sleeping.png)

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
- **Clipboard history:** The clipboard button opens a horizontal history of
  recent text, images, and files. Click any card to put it back on the
  clipboard; entries persist across launches and concealed password-manager
  content is skipped. Pin entries to keep them across clears, recognize text in
  clipboard images (OCR), or summarize text with Apple's on-device Foundation
  Models. **⌘⇧V** quick-pastes the latest text entry at the cursor.
- **Quick timer & Pomodoro:** The timer icon opens a compact preset menu (5,
  15, 25, or 45 minutes) plus a 25/5 Pomodoro cycle that alternates focus and
  break phases. An active timer shows its remaining time in the island and in
  the closed notch, and plays a sound plus a notification when a phase ends.
- **Now Playing:** Music and Spotify tracks appear with album artwork. When
  artwork is unavailable Raf falls back to the media app's icon, then to a
  small equalizer.
- **Apple Intelligence chat:** The sparkles button opens a chat bar inside the
  island for talking directly to Apple's on-device model (macOS 26+). Replies
  can be copied back to the clipboard; everything stays on this Mac.
- **Closed-island activities:** Shelf count, timer, music, the next calendar
  event, and battery can each fill the closed island's wings. Everything is
  personalizable in Settings → Music & Island: enable/disable each widget,
  choose its wing (left/right), reorder by priority, and set the wing width —
  the island expands horizontally to fit. Battery plugs/unplugs are detected
  instantly via IOKit, and by default the battery only appears while charging
  or at/below a configurable threshold (default 20%). The calendar lookahead
  window is adjustable too, and calendar/battery only open the peak on their
  own if you enable that in settings.
- **Island cat:** A pixel-art cat occasionally strolls across the closed
  island, passing invisibly behind the physical notch. It pauses in a wing
  center to eat, play with a yarn ball, groom, or stretch, and falls asleep
  with animated `zZ` — staying asleep until a new wing icon appears. If music
  starts while it sleeps, it angrily runs to the other wing (red anger mark
  overhead). Toggle it and trigger its animations for testing in
  Settings → Music & Island.
- **File action ring:** Pause a file drag over the island to reveal actions
  suited to that file type. Choose a ring slice to convert, resize, archive, or
  process the file; dropping in the center keeps the regular shelf behavior.

### New features demo

[Watch the file action ring demo](docs/assets/raf-new-features.mp4)

- **Post-add keep-alive:** After a new item is added, the shelf stays open about
  1 second even if the mouse leaves immediately, then closes.
- **Drag out:** Drag shelf items to Finder or other apps to copy them.
- **Finder integration:** Double-click a row to open it; right-click menu to
  reveal it in Finder.
- **Full-screen aware:** A menu setting hides the closed island while a
  full-screen app covers the display. Moving the mouse to the top center still
  opens the shelf.
- **Settings window:** Right-click the tray icon for a slim menu (open/close,
  add files, clipboard history, Settings, quit). All preferences live in a
  grouped Settings window (General, Appearance, Music & Island, Clipboard,
  Apple Intelligence, About), including manual update checks against GitHub
  Releases. While running, Raf re-checks every 6 hours (and once a day on
  launch): a new version asks before updating — approve with the
  auto-update box ticked and future checks install silently in place
  (download, verify, swap, relaunch); the same switch lives in Settings →
  About.
- **Languages:** English by default. Switch to Turkish anytime in Settings →
  General; the choice is remembered.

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
  required for the shelf itself. The optional **⌘⇧V** quick paste asks for
  Accessibility only because it has to synthesize the paste keystroke; turn it
  off in Settings → General if you don't grant it.
- Clipboard OCR uses Vision, summaries use Apple's on-device Foundation
  Models (macOS 26+) behind a weak framework link, so older macOS versions
  simply hide those actions.
- The panel runs as a `nonactivatingPanel`: opening the shelf does not steal
  focus from the frontmost app. A custom `NSHostingView` is used so the panel
  can also receive the first click.
- The island is attached to the top edge of the screen. The top corners are
  square; only the bottom corners are rounded. The top inset is computed from
  the menu bar and notch height so it reads as one piece with the black top
  region.
- Clipboard history polls `NSPasteboard.changeCount` at a low frequency. It
  skips concealed and transient pasteboard types and stores at most 24 items.
- Pure Black uses an opaque `NSView` that draws `NSColor.black` directly and
  forces a dark appearance, so wallpaper tinting, vibrancy, and appearance
  changes cannot lighten it.
- Full-screen detection uses the public window list and checks whether the
  frontmost app has a layer-zero window covering the active display.
- When closing, the island does not shrink to a point. It settles to the same
  size and position as the physical notch at the top of the screen. On displays
  without a notch it becomes a short horizontal bar. Opening expands this area
  downward and outward into the full shelf. Animations use the SwiftUI spring
  effect.
