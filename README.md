# Spaces — Mission Control for Omarchy

**Swipe up with three fingers and see every workspace at once, with live thumbnails of
the windows on each one. Click a space to switch to it, or a window to jump straight to it.**

Built for Omarchy 4 ("Quattro") and its Quickshell/QML shell. Pure QML — **no compositor
plugin, nothing to compile, nothing to rebuild when Hyprland updates.**

![Spaces overview with two workspaces](screenshot.png)

*A capture from a real Omarchy 4 session: two workspaces, each card a live thumbnail of its window. Personal text in the background is blacked out.*

---

## Why this exists

Hyprland ships no overview effect. The usual answer is the
[`hyprexpo`](https://github.com/hyprwm/hyprland-plugins) compositor plugin, which has to be
compiled against Hyprland's own headers and **rebuilt every single time Hyprland updates** —
a standing breakage risk on a rolling release, which is why a lot of people never bother.

It turns out you don't need it. Quickshell's `ScreencopyView` can capture a window directly
through the `hyprland-toplevel-export-v1` protocol, which Hyprland already advertises. So the
thumbnails are real, they are live, and the whole thing is about 400 lines of QML that survives
every Hyprland update untouched.

**Windows on inactive workspaces capture correctly** — that was the thing most likely to sink
this approach, and it doesn't. Any window the compositor won't hand over gets a labelled
placeholder with its app icon instead, so the overview still answers "what have I got open over
there".

## How it fits

```mermaid
flowchart LR
  gesture["3-finger swipe up<br/>or a key bind"] -- "omarchy-shell shell toggle" --> qml["Spaces.qml<br/>overlay"]
  hypr["Hyprland IPC<br/>workspaces, toplevels, lastIpcObject"] --> qml
  qml -- "window geometry" --> model["Model.js<br/>layout and selection maths"]
  qml -- "captureSource: Toplevel" --> sc["ScreencopyView<br/>hyprland-toplevel-export-v1"]
  qml -- "click or 1-9" --> ctl["hyprctl dispatch<br/>hl.dsp.focus"]
  theme["qs.Commons<br/>Color, Style"] --> qml
```

| File | Role |
|---|---|
| `Spaces.qml` | the overlay: cards, thumbnails, keyboard and mouse handling |
| `Model.js` | pure layout functions (window rectangles, grid, selection movement) |
| `manifest.json` | Omarchy plugin manifest (`jamie.spaces`, an overlay kept loaded) |

## Requirements

- **Omarchy 4.0+** (the Quickshell shell — this will not work on Omarchy 3.x/Waybar)
- **Hyprland** with `hyprland-toplevel-export-v1` (0.56.2 confirmed)
- A Nerd Font, which Omarchy already installs

## Quick start

Prerequisites: see Requirements above. There is nothing to build and no test suite; install, bind, summon.

```bash
omarchy plugin add https://github.com/TopFiend3297401/omarchy-spaces.git --enable
```

Then bind it to a gesture. In `~/.config/hypr/input.lua`:

```lua
local spaces = "omarchy-shell shell toggle jamie.spaces '{}'"

hl.gesture({ fingers = 3, direction = "up",
  action = function() hl.dispatch(hl.dsp.exec_cmd(spaces)) end })
hl.gesture({ fingers = 4, direction = "up",
  action = function() hl.dispatch(hl.dsp.exec_cmd(spaces)) end })
```

> Three **and** four fingers, because macOS accepts either. They don't clash — gestures only
> collide when they share a finger count *and* an axis.

Or bind a key instead, in `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + TAB", "Spaces", "omarchy-shell shell toggle jamie.spaces '{}'")
```

Reload with `hyprctl reload`, and check it's clean with `hyprctl configerrors`.

## Using it

| | |
|---|---|
| **Click a space** | switch to that workspace |
| **Click a window** | focus that window, wherever it is |
| **`1`–`9`** | jump straight to that workspace |
| **arrow keys** | move the selection |
| **`enter`** | switch to the selected space |
| **`esc`** or click the backdrop | close |

Swiping up again also closes it — the binding above is `toggle`. macOS closes Mission Control
with a swipe *down*, which isn't available here: up and down collapse to a single axis in
Hyprland's gesture system, so a 3-finger-down gesture would clash with the 3-finger-up one.

## How it works

`Hyprland.workspaces` gives every workspace; `workspace.toplevels` gives the windows on each.
Window geometry comes from `lastIpcObject` (`at` and `size`, in global layout coordinates —
the monitor origin is subtracted before scaling). Each window is drawn as a `ScreencopyView`
whose `captureSource` is the **wlr `Toplevel`**, reached via `hyprToplevel.wayland`.

Everything is themed through `qs.Commons` — `Color.accent`, `Style.font.*` — so it follows
your Omarchy theme live, with no configuration and no file watching of its own.

### Things worth knowing if you fork this

- ⚠️ **Omarchy 4 runs Hyprland in Lua mode, and the legacy dispatcher syntax is a hard error.**
  `hyprctl dispatch workspace 2` returns `')' expected near '2'`. This matters more than it
  sounds: **Quickshell's own `HyprlandWorkspace.activate()` emits exactly that legacy form**,
  so it cannot be used. The working forms are:
  ```
  hyprctl dispatch 'hl.dsp.focus({ workspace = "2" })'
  hyprctl dispatch 'hl.dsp.focus({ window = "address:0x…" })'
  ```
  `hl.dsp.focus` accepts only `direction, monitor, window, urgent_or_last, last` — passing
  `address = …` is rejected outright.

- ⚠️ **`omarchy-shell shell rescanPlugins` will not reload a `keepLoaded: true` plugin that is
  already instantiated.** The Loader keeps its item, so your edits appear to do nothing. Use
  `omarchy restart shell` for structural changes.

- ⚠️ **A freshly added plugin races its own hot-reload.** Summoning about a second after
  `omarchy plugin enable` silently does nothing at all. Give it a moment.

- ⚠️ **Nerd Font glyphs in Unicode plane 15 (`U+F0xxx`, 4-byte UTF-8) get truncated** if they
  pass through a shell heredoc — they arrive as 3-byte `U+F050` plus a stray digit and render
  as garbage. Build them with `String.fromCodePoint(0xF0509)` and keep the source ASCII.

- **The shell swallows QML load failures silently.** To get real error messages, make a scratch
  directory with symlinks to the shell's `Commons/` and `Ui/`, add a `shell.qml` that `Loader`s
  your file, run `qs -p <dir> -n`, and read
  `/run/user/1000/quickshell/by-pid/<pid>/log.log`.

## Related

Built while getting a Samsung Galaxy Book2 Pro fully working on Omarchy. The hardware half of
that work — four dead Fn keys, AMOLED brightness that no backlight interface can control, and a
touchpad that only half-disables — lives in
**[galaxybook2-omarchy](https://github.com/TopFiend3297401/galaxybook2-omarchy)**.

## Licence

MIT, see [`LICENSE`](LICENSE). No third-party code is vendored; it uses Quickshell and Hyprland APIs at runtime.
