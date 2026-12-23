# WindowThrow

WindowThrow is a macOS 26+ menu bar utility for moving and resizing windows. WindowThrow is free and open source under the [MIT License](LICENSE). The app and its GitHub Pages site share this repository.

## Use WindowThrow

Download the latest release from [GitHub Releases](https://github.com/ciscoriordan/windowthrow/releases), unzip it, move **WindowThrow.app** to Applications, and open it. WindowThrow appears in the menu bar. It requires macOS 26 or later.

Allow WindowThrow under **System Settings → Privacy & Security → Accessibility** so it can move and resize windows in other apps. No account, payment, companion Shortcut, or license key is needed.

Select a window in another app and open **Placement Grid** from the WindowThrow menu bar item or press ⌃ Control + ⌥ Option + ␣ Space. Drag across the cells to move the window on release. The arrow keys (← ↑ ↓ →) move the selection, ⇧ Shift with an arrow key extends it, ↩ Return places the window, and ⎋ Escape closes the grid. Tap ⌥ Option to subdivide the grid and tap it again to return to the base size. Use the grid’s row and column controls to change its base size while it’s open.

Choose **Settings…** from the WindowThrow menu bar item or press ⌘ Command + Comma when WindowThrow is active. The settings toolbar switches between General, Keyboard, Trackpad, and Layout. WindowThrow remembers the last pane you opened.

In **Settings → Keyboard** or **Settings → Trackpad**, add distinct bindings. Several bindings can run the same action, including one for a custom grid region. WindowThrow flags shortcut conflicts and exact duplicates.

WindowThrow recognizes two- to five-finger swipes, taps, pinches, and spreads. The suggested gestures use ⌥ Option with three fingers. Each gesture and modifier combination can have its own action.

Open **Suggested Shortcuts** or **Suggested Gestures** to add bindings individually or use **Add All Available**. Adding suggestions preserves any inputs you have already assigned. Selecting a binding shows its keys on a keyboard or its finger count and motion on a trackpad. The same preview updates while you record a shortcut or edit a gesture.

| Suggested input | Action |
| --- | --- |
| ⌃ Control + ⌥ Option + ␣ Space | Open the placement grid |
| ⌃ Control + ⌥ Option + ← Left or → Right | Move to the corresponding half |
| ⌃ Control + ⌥ Option + ↑ Up | Fill the display |
| ⌃ Control + ⌥ Option + Z | Undo the last move of the selected window |
| ⌥ Option with a three-finger swipe left or right | Move to the corresponding half |
| ⌥ Option with a three-finger swipe up or down | Fill the display or undo |

In **Settings → Layout**, choose the opening grid size and whether to reset to it on every open. WindowThrow otherwise remembers size changes made in the panel. You can turn off the placement preview, turn on animations for moves within a display, or enable separate horizontal and vertical gaps and four screen-edge margins. Every gap and margin defaults to 0 pt. WindowThrow uses each display's visible area and respects window size constraints set by other apps and the macOS Reduce Motion setting. Exit native full screen before tiling a window. The undo history lasts for the current session.

In **Settings → Layout**, enable **Snap windows when dragged to display edges**. Drag a window by its title bar and bring the pointer near an edge or corner. Snap zones extend inward and scale with the display. On a landscape display the sides snap to halves, the corners snap to quarters, the top fills the display, and the bottom offers thirds and two-thirds. On a portrait display, the sides offer vertical thirds and the bottom snaps to the lower half. Release over the preview to place the window. Undo restores its position before the drag. To use WindowThrow’s placement, turn off the drag-to-tile and drag-to-fill options under **System Settings → Desktop & Dock**.

To set your own distances in **Drag to Snap**, drag a blue edge handle or an orange corner handle in the preview. This switches to custom distances using the selected display’s current sizes. You can also turn off **Use automatic snap distances** and enter **Edge distance** and **Corner distance** in points. A corner target extends inward from both adjacent edges. WindowThrow limits long distances on smaller displays so the placement zones stay reachable.

In **Settings → General**, you can start WindowThrow at login, hide its menu bar icon, keep Placement Grid open, and cycle displays with repeated placement shortcuts. With cycling on, using the same shortcut again on the same window applies that layout on the next display. Clicking another window while the grid is kept open lets you place that window next. If you hide the menu bar icon, reopen WindowThrow from Finder to get to Settings.

## Build

Use Xcode with the macOS 26 SDK or later. Open `Mosaic.xcodeproj`, or run:

```sh
xcodebuild -project Mosaic.xcodeproj -scheme WindowThrow -derivedDataPath .build test
open .build/Build/Products/Debug/WindowThrow.app
```

Debug builds appear as **WindowThrow Debug** in macOS privacy settings and have separate preferences and Accessibility permission. WindowThrow uses the public Accessibility API for controlling windows and dynamically loads the private macOS MultitouchSupport framework for multi-finger gestures. The app is intentionally not sandboxed and is distributed outside the Mac App Store. Changes to that private framework in future macOS versions may affect gesture support.

After adding or moving source files, run `xcodegen generate` and commit the regenerated project.

WindowThrow imports settings from the previous bundle ID when it first opens under the new ID. Debug and release builds import their respective settings. Approve Accessibility for the new bundle ID in System Settings.

The Mac app compiles `Mosaic/AppIcon.icon` as their primary app icon. Edit the icon in Icon Composer. The four windows and their controls are SVG layers in `Mosaic/AppIcon.icon/Assets/`, and Icon Composer uses the system's automatic background. After changing the layers, run `python3 scripts/render-icons.py` with `rsvg-convert` installed to regenerate the transparent website mark.

WindowThrow uses an outlined Oleo Script Bold wordmark in Settings and on the website. The source font and SIL Open Font License are in `design/fonts/`. To regenerate both SVGs, install `fonttools` and `uharfbuzz` and run `python3 scripts/render-wordmark.py`.

## Release

With a Developer ID Application certificate and a configured `notarytool` Keychain profile, run:

```sh
scripts/package-release.sh 'Developer ID Application: Company (TEAMID)' 'notary-profile'
```

The script builds the current commit for Apple silicon and Intel, signs and notarizes the app, staples its notarization ticket, and creates a ZIP in `.build/releases/`. Upload that ZIP to a GitHub Release. Do not distribute an unsigned or unnotarized build as the official download.

## Website

GitHub Pages builds `main:/docs`. Preview locally with `python3 -m http.server --directory docs`. The custom domain is `windowthrow.com`.

After publishing a release, update the `direct-download` link and filename in `docs/index.html` to match the new ZIP asset. Check that the homepage downloads the signed app directly.

The site uses a white background and self-hosts the Instrument Sans Latin web font and its SIL Open Font License in `docs/assets/`. [Instrument Sans source](https://github.com/Instrument/instrument-sans)

The homepage links to the latest GitHub Release. The download button’s highlight sweep follows the system’s Reduce Motion setting.

The homepage explains WindowThrow's trackpad gestures, keyboard shortcuts, and drag-to-snap placement. The hero cycles a TextEdit window through the four corners, the full area below the menu bar, and both halves. A cursor drags the title bar, three fingers swipe across the trackpad, and the shortcut keys light up on the illustrated 14-inch M5 MacBook Pro. The display uses the model’s proportions, rounded top corners, and centered camera notch. The site shows a still frame when the system's Reduce Motion setting is on. [14-inch M5 MacBook Pro technical specifications](https://support.apple.com/en-us/125405)

Namecheap hosts the DNS records for `windowthrow.com`. The apex points to GitHub Pages and `www` points to `ciscoriordan.github.io`. Cloudflare hosts the previous domain and forwards `support@mosaicwindowmanagement.com` to the support inbox. The site includes dedicated support and privacy pages.

## License

WindowThrow’s original source code and documentation are available under the [MIT License](LICENSE). The included fonts are licensed separately under the SIL Open Font License; see [Oleo Script](design/fonts/OleoScript-OFL.txt) and [Instrument Sans](docs/assets/instrument-sans-OFL.txt). Third-party names and marks remain the property of their respective owners.

Contributions and bug reports are welcome through [GitHub Issues](https://github.com/ciscoriordan/windowthrow/issues).
