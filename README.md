# Raf

Raf is a small, focused menu bar app for macOS. When you move the mouse to the
top center of the screen, a Dynamic Island style black island opens by merging
with the menu bar. You can drag-and-drop files and folders onto the island and
quickly act on the items you hover over.

This app was built with [opencode](https://opencode.ai) and the
DeepSeek V4.1 Flash model.

![The Files tab of the Raf island](docs/assets/raf-files.png)

## File action ring

Hold a file drag over the island for a moment and a ring opens under the
cursor, offering only the actions that fit what you are dragging. Point at a
slice and let go; drop in the center to just keep the files on the shelf.

![Action rings for an image, a PDF and a ZIP archive](docs/assets/raf-drop-ring.png)

| Dragged item | Actions |
| --- | --- |
| Image | Convert to JPG, PNG or HEIC · 50% smaller · Upscale 2× · Compress · Make PDF · Strip EXIF · Zip |
| PDF | Unlock · Split pages · Rotate 90° · Pages → PNG · Make PDF · Zip |
| Archive | Extract · Zip |
| Text file | Make PDF · Zip |
| Folder or several files | Zip (plus Make PDF when they include images or PDFs) |

Everything runs on your Mac. Results are written next to the originals, never
overwriting them, and are added to the shelf.

## Works with Claude Code

### A cat that works when Claude does

While a [Claude Code](https://claude.com/claude-code) session on your Mac is
busy, the pixel cat plays with a ball of yarn in the closed notch. When the
work is done it celebrates, with an optional completion sound.

![The cat playing with yarn beside the notch](docs/assets/raf-claude-cat.png)

Raf notices this by reading the session status files in `~/.claude/sessions`.
That is an internal Claude Code format, so a future Claude Code update may
change it. You can turn the indicator off in Settings.

### Chat through Claude Code

Pick **Claude Code** from the provider menu in the Chat tab to talk to Claude
with the `claude` CLI you are already signed in to. The default model is
`haiku`; `sonnet` and `opus` are one menu away.

![The Chat tab using Claude Code](docs/assets/raf-claude-code.png)

- Messages are sent to Anthropic and count against your plan.
- Raf's own chat tools are not available with this provider. It gets no tools
  at all unless you attach a folder, and then only read-only ones.
- Requires Claude Code to be installed and signed in.

## Features

- **Dynamic Island shelf:** Move the mouse to the top center and the island
  grows out of the notch; move away and it springs back.
- **Four tabs:** Files, Clipboard, Notes and Chat, one at a time. Other actions
  (paste, screenshot, color picker, timer, Now Playing, Settings) live in the
  `⋯` menu.
- **Drag in, drag out:** Drop several files or folders at once, and drag them
  from the shelf into Finder or other apps. The shelf survives restarts.
- **Row quick actions:** Hover an item to **Copy**, **Cut** or remove it,
  double-click to open it, right-click to reveal it in Finder.
- **Clipboard history:** Recent text, images and files. Click to copy again,
  pin entries, recognize text in images (OCR), or summarize text on-device.
  Concealed password-manager content is skipped. **⌘⇧V** quick-pastes the
  latest text entry.

  ![The Clipboard tab](docs/assets/raf-clipboard.png)

- **Notes:** Notebooks for quick jotting, saved on your Mac.
- **AI chat:** Apple Intelligence (macOS 26+, on-device), Ollama, LM Studio,
  any OpenAI-compatible server, or Claude Code. Switch providers right from
  the Chat tab.
- **Timer and Pomodoro:** 5, 15, 25 or 45 minutes, or a 25/5 cycle, with the
  remaining time shown in the closed notch.
- **Now Playing:** Music and Spotify tracks with artwork.
- **Closed-island activities:** Shelf count, timer, music, next calendar
  event, battery and AI activity can each sit in a wing beside the notch.
  Choose and order them in Settings.
- **Island cat:** A pixel-art cat strolls behind the notch, eats, plays,
  grooms and sleeps.

  ![The sleeping island cat](docs/assets/raf-cat-sleeping.png)

- **Full-screen aware**, an in-app updater that checks GitHub Releases, and
  English or Turkish.

Raf never copies, moves, or deletes your files. It only stores references.
**Cut** puts the path on the clipboard and removes it from the shelf; the file
stays where it is on disk. The action ring only ever creates new files.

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
- Claude Code activity is checked every 1.5 seconds; only the `.json` status
  files are read.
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
