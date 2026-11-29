<img src="docs/icon.png" width="128" alt="dotm icon: five dots in a row, the last three fading out">

# dotm

A small menu bar manager for macOS 27. Hide the menu bar icons you rarely need, reach them from one icon, and put the rest in the order you want.

## Use

- **Left-click** dotm's icon: a panel drops under the menu bar with your hidden apps. Click one to show it and open its menu; it hides again on your next click elsewhere (or after 15 s).
- **Right-click** dotm's icon: the arranger opens. Drag icons along the **Menu bar** strip to reorder them, or onto the **Hidden** strip to hide them. The strips read left to right, like the menu bar.
- In the arranger you can also pick one of three icons for dotm (applies instantly) and turn on **Open at login**.
- Clicking the clock still opens Notification Center while apps are hidden.

## Requirements

- macOS 27 (uses macOS 27 internals; earlier versions are not supported)
- Accessibility permission: to read and move menu bar items
- Screen Recording permission (optional): to show the real icons instead of app icons

dotm asks for both on first launch.

## Build

```bash
./build.sh install
```

Builds a release, assembles and signs `build/dotm.app` with your "Apple Development" certificate (override with `IDENTITY=...`), runs the self-check, and copies it to `/Applications`. A stable signature keeps the permissions granted across rebuilds.

The app icon is `Resources/AppIcon.icon`, an Icon Composer file (open it in Xcode's Icon Composer to edit). `build.sh` compiles it with `actool`, and macOS 27 adds the Liquid Glass, dark and tinted looks.

dotm has to run from `/Applications`: macOS 27 only lets apps installed there stay visible while others are hidden.

## How it works

macOS 27 draws every menu bar item in one system process (`MenuBarAgent`) and offers no public API to hide or move other apps' items, so dotm relies on private behaviour. Each piece is isolated in its own file:

| File | What it does |
|---|---|
| `MenuBarVisibility.swift` | Hides apps through the private `MenuBarClientCore` allow-list (the API behind exam mode). Hiding ends when dotm quits, so a crash never leaves icons stuck hidden. |
| `MenuBarInventory.swift` | Lists menu bar items and their positions through Accessibility. |
| `ItemMover.swift` | Reorders items with synthetic ⌘-drags. macOS doesn't save these moves, so dotm stores the order and re-applies it. |
| `IconStore.swift` | Captures each icon from the menu bar window with ScreenCaptureKit. |

## Known limits

- Hiding works per app, not per icon, and only for apps installed in `/Applications`.
- Spotlight, Siri, Focus, Now Playing and the input menu are hidden by macOS whenever any app is hidden; Wi-Fi, battery, sound and Control Center stay visible.
- Opening the arranger briefly shows every icon while dotm rescans the bar.
- Main display only.
- A macOS update can break any of the private pieces above.
