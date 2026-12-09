# Fenced

Fences for the KDE Plasma 6 desktop. A fence is a titled box on the desktop that holds desktop icons. Drag icons into it to tidy them away. Drag them out to put them back.

![A fence called "Programs" holding app icons](docs/screenshot.png)

## Features

- **Drag and drop:** drag icons from the desktop into a fence, between fences, or back out. You can also drop in files from Dolphin or apps from the launcher.
- **Tabs:** split a fence into tabs such as *Streaming*, *Games* and *Social*. The tabs replace the title bar. Drop icons onto a tab to move them there. Hovering a dragged icon over a tab opens it, and scrolling over the tabs switches between them.
- **Roll up:** double-click the title bar to collapse a fence to just its title. You can make a rolled-up fence open while the pointer is over it.
- **Arranging:** sort by name, type or date modified, or drag icons into your own order.
- **Selecting:** click, Ctrl+click, Shift+click, drag a selection rectangle, or press Ctrl+A. Actions apply to everything selected.
- **Icons:** set the size, the gaps between icons, how many lines of name show, and whether icons spread across the full width. Hold Ctrl and scroll to resize icons quickly.
- **Plasma themes:** use your Plasma style's background (solid or translucent), your colour scheme, a custom colour, or no background at all.
- **Blur:** blur the wallpaper behind a fence, matching your KWin blur effect (Blur or [Better Blur DX](https://github.com/xarblu/kwin-effects-better-blur-dx)) or using your own settings.
- **Title bar:** show or hide it, set its alignment and size, and show the icon count when the fence is rolled up.
- **Keyboard:** arrow keys move, Enter opens, Delete moves to the Trash, Esc clears the selection.
- **Lock:** stop icons being added, removed or moved by accident.
- **Menus:** right-click an icon to open it, move it back to the desktop, move it to the Trash, or open its Properties. Right-click a fence for sorting, icon size, rename, roll up, lock and settings.
- **Clicks:** opens icons with a single or double click, following your system setting by default.

## Requirements

- KDE Plasma 6.0 or newer
- `bash`, `kioclient`, `gio`, `file` and `dbus-send`. A normal Plasma desktop already has these.

## Install

```sh
git clone https://github.com/Bloxmine/kde-fenced.git
cd kde-fenced
./install.sh
```

Then right-click the desktop, choose **Add or Manage Widgets…**, and drag **Fenced** onto the desktop. Add one widget for each fence you want, then resize and place it.

Without the script:

```sh
kpackagetool6 -t Plasma/Applet -i .   # install
```

## Update

```sh
git pull
./install.sh                                   # or: kpackagetool6 -t Plasma/Applet -u .
systemctl --user restart plasma-plasmashell    # reload Plasma to load the new version
```

## Uninstall

First use **Return All Icons to Desktop** on each fence, then remove the fences. After that, run:

```sh
kpackagetool6 -t Plasma/Applet -r io.github.bloxmine.kdefenced
```

## Using fences

| To… | Do this |
| --- | --- |
| Put an icon in a fence | Drag it from the desktop onto the fence |
| Take it out | Drag it onto the desktop and choose *Move Here*, or right-click it and choose **Move Back to Desktop** |
| Rearrange icons | Drag them within the fence. This switches the fence to **Manual** order. |
| Roll a fence up or down | Double-click its title bar |
| Rename a fence | Right-click the title bar and choose **Rename Fence…** |
| Add a tab | Right-click the fence and choose **Add Tab**, then type its name |
| Move icons to another tab | Drop them on the tab, or right-click them and choose **Move to "…"** |
| Rename, reorder or remove a tab | Right-click the tab. Removing a tab puts its icons back on the desktop. |
| Resize icons | Hold Ctrl and scroll over the fence, or right-click and choose **Icon Size** |
| Change the look | Right-click the fence and choose **Configure Fence…** |

## How it works

A fence stores its icons in a hidden folder, `~/Desktop/.fences/<folder>`. Plasma doesn't show hidden folders on the desktop, so icons in a fence disappear from the desktop. Each fence uses a different folder, set under *Configure → General → Storage folder*.

Tabs live inside the fence's folder. The first tab is the folder itself. Each extra tab is a hidden subfolder in `.tabs/`, and `.fence-tabs` stores the tab names and order. So restoring a fence by its folder name brings its tabs back too. Each tab has its own manual order.

- Icons dragged from the desktop or another fence are **moved**.
- Files dropped from anywhere else get a **shortcut** (symlink) instead. The original file stays where it is.

Removing a fence widget does **not** delete its icons, but they stay hidden. Use **Remove Fence** from the fence's right-click menu: it returns the icons to the desktop first. If you removed a fence another way, add a new one and enter the old folder name under *Storage folder*.

## Blur

Turn it on under *Configure Fence… → Appearance → Blur*. It looks best with a see-through background, such as *Plasma style, translucent* or a lower opacity.

KWin can't blur behind desktop widgets. They're drawn inside the desktop window together with the wallpaper, so there's nothing behind them for KWin to blur. Fenced blurs the wallpaper itself instead.

With **Match the desktop's blur effect**, Fenced reads your blur effect's settings from `~/.config/kwinrc` and copies them:

- **Better Blur DX:** strength, noise, brightness, saturation and contrast.
- **KWin's built-in Blur:** strength and noise.

Fenced uses the same strength scale and colour formula as these effects, and picks up changes within about 15 seconds. Better Blur DX's refraction ("liquid glass") isn't copied. If no blur effect is enabled, or you choose **Custom**, the sliders on that page are used instead.

The blur only includes the wallpaper, not desktop icons or windows behind the fence.

## Troubleshooting

To see errors, watch Plasma's log while you use a fence:

```sh
journalctl --user -f | grep -i -e fenced -e plasmashell
```

If a change doesn't show up after updating, restart Plasma with `systemctl --user restart plasma-plasmashell`.

## Development

The QML is loaded straight from the package, so you can edit, run `./install.sh`, and restart Plasma to see changes. After editing a shader in `contents/shaders/`, rebuild it with `tools/build-shaders.sh`; this needs Qt 6's `qsb`.

## Licence

GPL-2.0-or-later. See [LICENSE](LICENSE).
