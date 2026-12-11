# AnyShelf

![AnyShelf](docs/anyshelf.png)

A drop shelf for macOS: drag anything to the edge of the screen and a shelf slides out to hold it, so you can pick it up again later and drop it somewhere else. Native on Apple silicon.

## Download

Requires **macOS 15 or later on an Apple silicon Mac** (M1 or newer).

1. Download **AnyShelf-0.1.zip** from the [latest release](https://github.com/Dsmywhh/AnyShelf/releases/latest), unzip it, and drag **AnyShelf.app** into **Applications**.
2. **First launch.** AnyShelf isn't signed with a paid Apple Developer ID yet, so macOS blocks it the first time ("Apple could not verify…"). Click **Done**, open **System Settings → Privacy & Security**, scroll down, click **Open Anyway** next to AnyShelf, and confirm. You only need to do this once.
   Prefer Terminal? This does the same:
   ```bash
   xattr -dr com.apple.quarantine /Applications/AnyShelf.app
   ```
3. AnyShelf needs no special permissions.

After updating to a new version you may have to allow it once more, for the same reason.

## Features

- **Opens at the screen edge you drag to** — left, right or bottom (bottom shelves lay out horizontally, above the Dock)
- **Appears where your cursor is**, not just in the middle of the edge
- **Multiple shelves** — drag to a new spot for a new shelf, or back to an existing one to reuse it
- Floats **above every app**, including full-screen apps, on every Space
- **Liquid Glass** shelves on macOS 26+: the desktop refracts through them, and they tint and swell when you drag something over
- Holds **files & folders** (by bookmark, so they're found even after being moved or renamed), **images** (saved as files), **text** and **links**
- Drag items out **one by one**, or drag the stack icon to take **everything at once**
- Double-click to open, right-click to reveal in Finder / copy / remove
- **Closing a shelf clears it** — files stay where they are; only images AnyShelf saved are deleted
- Shelves with items survive restarts
- **⌃⌥S** hides or shows all shelves; a menu-bar icon has the rest (new shelf, which edges are active, open at login)
- **No permissions needed** — edge detection polls the mouse and the drag pasteboard, and the shortcut uses Carbon hot keys, so neither needs Accessibility access

## Requirements

- macOS 15 or later (built and tested on macOS 27, Apple silicon)

## Build

Needs Xcode (or the Xcode command-line tools) with Swift 6.

```bash
./build.sh
cp -R build/AnyShelf.app /Applications/
```

`build.sh` draws the icon if needed, compiles a release build, and produces an ad-hoc signed `build/AnyShelf.app`.

## Tests

```bash
build/AnyShelf.app/Contents/MacOS/AnyShelf --selftest        # files, images, text and links via the real drop code
build/AnyShelf.app/Contents/MacOS/AnyShelf --geometry-test   # edges, placement at the cursor, multiple shelves
```

The geometry test briefly shows a few shelves on screen.

| File | What it does |
| --- | --- |
| `Sources/AnyShelf/ShelfStore.swift` | Items on a shelf, reading drops, QuickLook thumbnails |
| `Sources/AnyShelf/ShelfPanel.swift` | Floating panels, the multi-shelf manager, edge detection, hot key |
| `Sources/AnyShelf/ShelfView.swift` | The SwiftUI shelf (vertical and horizontal layouts) |
| `Sources/AnyShelf/main.swift` | App delegate, menu-bar icon and menu, tests |
| `Icon/make_icon.swift` | Draws the app icon |

## Notes

- The UI is currently in Chinese.

## Contact

Questions or ideas? Open an issue, or email wanghuihao1999@gmail.com.

## License

MIT — see [LICENSE](LICENSE).
