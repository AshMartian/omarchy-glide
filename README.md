# Glide — Mission Control for Omarchy

A fluid overview for Hyprland’s scrolling layout. Follow your fingers into Mission Control, rearrange windows with live previews, resize their widths, and return to the window you choose.

![Glide Mission Control with five demo windows](preview.png)

**Your windows, in flow.**

Four fingers to see the whole workspace. Drag to make room. Scroll the Glide bar control to move through your windows and reveal Launchpad at either end.

## Gestures

- **Scroll over Glide in the bar:** navigate between columns, reveal the edge launcher, and cross to the opposite end. Click opens Mission Control; right-click opens settings.
- **Four fingers sideways:** scroll continuously through tiled windows, with adjustable sensitivity and momentum.
- **Four fingers up:** zoom into Mission Control over your blurred wallpaper.
- **Four fingers down in Mission Control:** return to the window you freshly hover. Keeping the pointer still preserves the original focus.
- **Four fingers down on the desktop:** stretch the focused window toward fullscreen. Release below the boundary to spring back; cross it to stay fullscreen.
- **Drag a preview:** reorder windows while neighbouring previews make room.
- **Drag a preview’s left or right edge:** resize its column, up to the monitor width.
- **Two fingers up over a preview:** move it toward dismissal. Pass 40% of the preview height to close; release earlier to spring back. Momentum cannot close another window.

![Glide’s optional bar navigation control](media/bar-navigation.png)

## Requirements

Glide currently targets **Omarchy 4.6.3, Hyprland 0.57.2, Quickshell 0.3.2** and the scrolling layout. Other versions are unverified. The native backend must be built against the running compositor’s matching SDK; rebuild after Hyprland updates. Glide checks the ABI before loading.

Build dependencies: a C++26 compiler, `pkg-config`, Hyprland development headers, Lua 5.4 development headers, and JsonCpp. Runtime dependencies include Python 3, `hyprctl`, Omarchy Shell and its Qt modules. The installer does not install packages, fetch scripts, or require root.

For integrated preferences, install **IntelligentWolf Settings 1.0.0** (`intelligentwolf.settings`). Glide provides its own settings panel when that application is absent or incompatible.

## Install

```bash
omarchy plugin add https://github.com/AshMartian/omarchy-glide --enable
bash ~/.config/omarchy/plugins/io.github.ashmartian.glide/setup.sh --configure
```

The second command is required: ordinary shell plugin installation does not execute native build scripts or change your gestures. It builds the backend locally, backs up `~/.config/hypr/input.lua`, adds a marked loader, and takes over unmodified four-finger swipes. Three-finger gestures remain available. Review existing custom four-finger actions before enabling Glide.

Right-click Glide’s optional bar button to open preferences. Left-click opens Mission Control. No new keyboard shortcuts are installed. The optional scroll area belongs to the Glide widget; existing clock, volume and other bar controls keep their own wheel actions. Add Glide using Omarchy’s bar editor, or run `omarchy bar put io.github.ashmartian.glide --section centerBegin`.

## Settings in Omarchy

After `setup.sh --configure`, open **Omarchy Settings → Mouse and touchpad → Glide**. You can adjust:

- Mission Control and horizontal four-finger scrolling.
- Scroll sensitivity, direction, momentum and momentum strength.
- Fullscreen pull distance.
- Two-finger dismissal sensitivity.
- Edge Launchpad, top-bar direction, sensitivity, repeat delay and navigation area width.

Changes apply to the next gesture without logging out. The dismissal boundary remains 40%, regardless of sensitivity.

All controls use one preferences file:

```text
~/.config/omarchy/plugin-settings/io.github.ashmartian.glide.json
```

Glide has no separate per-monitor or bar-instance preference store. `settings-schema.json` defines the integrated controls and installation defaults. These preferences are deliberately separate from the bar-widget schema, whose values belong to individual bar instances.

### Compatibility integration

The currently supported Settings release has no extension-page API. Glide therefore installs a small, marked `Loader` in the user-installed Settings plugin’s `pages/Pointer.qml`. It validates the host version and expected structure, saves a timestamped backup, and preserves the existing controls. It never modifies `/usr/share/omarchy`.

The renderer lives under `~/.config/omarchy/settings-integration/glide/`; its descriptor is `~/.config/omarchy/settings-sections.d/io.github.ashmartian.glide.json`. It accepts bounded boolean and integer schemas, renders labels as plain text, and derives the preferences filename from the validated plugin ID.

If Settings is missing or its layout/version is unsupported, setup reports that it will use Glide’s fallback panel. An edited integration hook or component is left untouched and reported for manual review. The right-click shortcut uses the integrated page only while the supported host and hook are present; otherwise it opens the fallback.

Settings updates may replace the compatibility hook. **Rerun `setup.sh --configure` after updating or installing Settings** to recheck compatibility and restore integration. Existing preferences are retained. This compatibility bridge is not an upstream Omarchy extension API.

## Remove

Before removing the shell plugin, run:

```bash
bash ~/.config/omarchy/plugins/io.github.ashmartian.glide/setup.sh --remove
```

This removes the exact managed gesture loader and settings hook, unregisters the settings section, unloads the native backend, and reloads Hyprland. Other settings controls remain. User-edited managed blocks require manual review rather than being discarded. Preferences and timestamped backups are retained. Then remove Glide using Omarchy’s plugin manager.

The remaining locally built binary directory `~/.local/lib/glide/` can be deleted after unloading Glide.

## Development checks

```bash
python3 -m unittest discover -s tests -v
omarchy plugin validate .
bash ./setup.sh --build-only --output /tmp/glide-check.so
```

Do not ship a precompiled compositor plugin: compiler headers and the compositor ABI must match the target desktop.

## Preview assets

The screenshot shows the actual Glide overview running against five purpose-built demo windows, with an original SVG wallpaper included under `media/`. The demo content contains no personal applications or documents. All supplied preview assets are covered by the repository’s MIT license.

## Troubleshooting terminal windows

Glide’s unmodified four-finger gestures remain compositor actions when an app requests shortcut inhibition; keyboard shortcuts and other finger counts retain their normal behaviour.

If new Kitty terminals open maximized and resist column resizing, check Kitty’s saved maximize state. On desktops where native maximize requests are enabled, `remember_window_size no` in `~/.config/kitty/kitty.conf` lets the tiling layout choose startup widths. Existing maximized terminals must first be restored from maximize. This is an optional terminal preference, not a change made by Glide’s installer. Native maximize buttons remain available.
