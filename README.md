# My Ice for macOS 27

This fork uses macOS Menu Bar Controls to collapse a group of apps. The original Ice 0.11.12 window list no longer identifies individual items on macOS 27. The native build skips the original permission prompts, dividers, updater and event monitors.

## Install from a disk image

Use an Apple silicon Mac running macOS 27 or later. Quit My Ice before updating. Open the DMG and drag **My Ice** to **Applications**. If you already have a copy in `~/Applications`, replace it in that folder to keep a single installation. Eject the image and open the installed app. Follow the setup steps below for each Mac. A DMG carries the app only. Layouts, file access, login items and control permissions stay local to each Mac.

Images marked `-development` are for local testing. Gatekeeper can block them on another Mac. Use a notarized build for general distribution.

## Run locally

With Xcode 27 and an Apple Development identity, run `./build-native.sh`. The signed app goes to `~/Library/Developer/MyIce/My Ice.app`. To install in your Applications folder, quit My Ice and run `BUILD_DIR="$HOME/Applications" ./build-native.sh`. Use the same signing identity on subsequent builds. Set `SIGN_IDENTITY` if multiple identities are installed. The script builds for the current CPU without downloading packages. The original Xcode scheme also includes the legacy implementation for earlier macOS versions and requires its Swift packages and a signing team.

1. Open My Ice and click **Allow Access** in the macOS dialog. My Ice selects the Control Center settings file for you and remembers your approval on this Mac. If you cancel, click the My Ice menu bar icon to try again. Managing visibility works without Screen Recording, Accessibility, System & App Protection Override, Input Monitoring or Full Disk Access. Reading and invoking menu commands requires [additional permission](#automatic-menu-connections).
2. Drag an app from **Visible** to **Hidden** or click its icon. The default menu bar icon is **Dot**. Choose a different **Menu bar icon** at the top of the layout. Your choice applies immediately and persists across launches. Click the My Ice icon for the **Hidden Apps** panel. Right-click the icon or choose **Menu Bar Layout…** from the dropdown to reopen the layout. **Refresh** reloads the app list and visibility switches from macOS. Use it after adding an app or changing Menu Bar Controls. It leaves your saved group intact.
3. Turn on **Launch at Login** at the bottom of Menu Bar Layout to start My Ice automatically. If macOS requests approval, use **Approve in Login Items**. The switch uses the main app registration in **System Settings → General → Login Items & Extensions**.
4. Every launch collapses the saved Hidden group. A login launch never opens the file dialog automatically. If access is missing, click the My Ice menu bar icon to reconnect. A normal quit restores the icons and keeps your group.
5. Expand **Advanced** for **Restore All** and **Disconnect**. Both require confirmation. **Restore All** shows the icons My Ice hid and clears the saved group. **Disconnect** also closes file access and removes the saved bookmark. After disconnecting, click the My Ice menu bar icon to reconnect. Both actions leave the Control Center file and Launch at Login setting in place.

## Package a release

Run `./package-native.sh` for a local development DMG with the same prerequisites as the native build. The command tests and builds the source archive of the current commit in a temporary directory. It verifies the signed disk image, mounts it read-only and checks the app and Applications shortcut without launching or replacing My Ice. The output directory under `build/` contains the DMG, matching source archive and `SHA256SUMS`. Run `shasum -a 256 -c SHA256SUMS` from that directory to check both files.

For distribution outside the Mac App Store, follow [Apple’s notarization guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).

1. Set the intended version and increment the build number in `build-native.sh`. Commit the release changes and check out that revision on an Apple silicon Mac with Xcode 27.
2. Install a **Developer ID Application** certificate and its private key in Keychain. If multiple identities are available, set `SIGN_IDENTITY` to the full Developer ID Application identity name. Run `xcrun notarytool store-credentials MyIce` once and enter credentials at the prompts.
3. Run `NOTARY_PROFILE=MyIce ./package-native.sh --notarize`. This signs the app and DMG with secure timestamps, submits the DMG to Apple, waits for acceptance, staples and validates the ticket, then checks Gatekeeper. The command does not publish a release.
4. Review the submission log with `xcrun notarytool log <submission-id> --keychain-profile MyIce`. Test a downloaded copy on another Mac, including first launch and permission setup. Publish the verified DMG, matching source archive and checksums together with a tag pointing to the tested commit. Keep the previous release available for rollback.

## Reorder apps

Drag a tile within **Hidden** or **Visible** and release it where the insertion line appears. You can also drag between groups to choose a position, or click a tile to send it to the end of the other group. Drop outside both groups to cancel.

My Ice remembers each group’s order across refreshes and restarts. The dropdown follows **Hidden** order and skips apps that aren’t running. Reordering within **Visible** changes the layout page only. macOS controls the positions of icons on the system menu bar.

## Hidden Apps panel

Click My Ice to see a list of running apps in Hidden. Click outside or press Escape to dismiss it. Closed apps stay in Menu Bar Layout and reappear in the dropdown when running. Rows use the system selection highlight on hover and during keyboard navigation.

Menu Bar Layout uses standard Finder app icons in both groups and while dragging. The dropdown uses menu bar artwork from installed apps, including ArtCraft Launcher, Cat Cursor, Ollama, QQ and PICO Connect. When artwork is unavailable, the dropdown uses a neutral menu bar symbol. Live badges and dynamic artwork may differ.

### Automatic menu connections

**macOS 27.0–27.2** only supports system-wide control. The first time an app in Hidden is running, My Ice automatically requests access from macOS unless you already granted it. Approval lets My Ice control all apps and monitor input across your Mac. You can decline and still show and hide icons.

My Ice checks for approval for two minutes and starts connecting menus as soon as control and mouse-event access are available. If you approve later, reopen My Ice to run the startup connection again. My Ice won’t automatically ask again if you decline or revoke access. To retry, choose **Retry Menu Access…** from a hidden app’s submenu or **Advanced → Request Access…** in Menu Bar Layout.

**macOS 27.3 or later** supports per-app control. My Ice automatically requests control for running apps in Hidden. Apps that launch together are grouped into one request. Newly hidden apps and apps that start later are included when running. Each permission covers the entire target app. These automatic requests are limited to the named apps.

For per-app requests, My Ice remembers which apps it has already asked about, so declining or revoking permission won't cause repeated automatic prompts. Hover over a row and choose **Allow Control of [app]…** to retry. My Ice rechecks access when the panel opens and when you hover.

My Ice checks for a published menu before collapsing an icon and when connecting to a running app. Hovering or navigating with the keyboard displays available commands without changing visibility. Clicking a row temporarily reveals that icon for up to 15 seconds and requests its primary action when authorized. Selecting another app hides the previous one. Moving an app to Visible cancels its timer.

Some apps only attach a menu while it is open. If no commands are available, choose **Open Menu…** to let My Ice try the app’s menu action. If prompted, right-click the temporarily visible icon and press Escape to close its menu. To skip this step, click **Cancel** or press Escape while the prompt has focus. My Ice hides the icon when it detects the menu closing, when you cancel, or after 60 seconds. Apps that use custom windows may never expose a menu.

My Ice listens for menu events only during a temporary reveal of the selected app. It keeps live menu references in memory and discards them when an app exits or leaves Hidden. With per-app access alone, Cat Cursor 0.1.0 can require another right-click after either app restarts. No menu contents are saved to disk.

On macOS 27.3.1, if a request is pending, check **System Settings → Privacy & Security → System & App Protection Override → + → Recently Requested → My Ice → Choose Apps**. Add only the target app. **Ask First** can leave programmatic access unavailable. **Always** grants ongoing control of that target. Remove the target in the same settings to revoke access. Per-app control is sufficient for published menus and manual connection.

### Startup right-clicks

My Ice automatically connects running Hidden apps on every launch. Opening My Ice’s menu or editing the group interrupts a pass. With per-app permissions My Ice can read published menus and connect manually. Automatic right-clicks require both system-wide control and mouse-event access on all supported versions of macOS.

Full override lets the app control other apps and observe user input throughout your Mac. **Advanced → Request Access…** appears when full access is missing. Review or revoke the grant in **System Settings → Privacy & Security → System & App Protection Override**. See [Apple’s instructions for changing access](https://support.apple.com/en-us/149699). This feature needs no Screen Recording, Full Disk Access or helper process.

My Ice skips menus it can read directly. For other apps, it briefly reveals one icon at a time, checks the button’s process ID and position on the main display, then briefly moves the pointer over the button to right-click. It restores the pointer if you haven’t moved it, asks the app to dismiss the menu and restores the hidden state. Icons and menus can briefly appear. My Ice skips missing or ambiguous buttons and pauses for active input.

Apps such as QQ discard their menus on close. For a flat menu, My Ice keeps the last set of command titles, separators, checkmarks and enabled states in memory. Hovering shows that list while the icon stays hidden. Selecting an entry briefly reopens the original menu. My Ice invokes the command only if the running app and the complete menu still match and the command is enabled with a unique title. If the menu changed, choose directly from the fresh native menu. **Open Menu…** remains available when no usable menu was captured.

One switch controls all icons owned by an app. macOS controls the order, system items and overflow near the notch.

## Recovery and testing

My Ice changes the system's per-app visibility switches. The underlying `trackedApplications` preference format is undocumented and may change. The app checks for conflicting edits and reads back changes. Avoid editing the same switches concurrently. If My Ice is force-quit or access stops working, turn affected apps back on in **System Settings → Menu Bar → Menu Bar Controls**. Reopen My Ice or click **Reconnect…** in the layout if necessary. If macOS leaves **Allow Access** disabled, select the only enabled settings file, `group.com.apple.controlcenter.plist`, in the folder that opens. Turn off Launch at Login and quit or disconnect before uninstalling.

Run `Tests/NativeMenuBar/run.sh` for preference, grouping, row selection and artwork tests. For a live smoke test, open the panel and check that the entire group stays hidden. Click a running app, verify that only its switch turns on, then check that it turns off again after 15 seconds. Check that closed apps are absent, clicking outside dismisses the dropdown, and Menu Bar Layout still opens. With per-app access enabled, compare hover and left click with the app’s own menu and primary action.

---

## Original Ice documentation

<div align="center">
    <img src="Ice/Assets.xcassets/AppIcon.appiconset/icon_256x256.png" width=200 height=200>
    <h1>Ice</h1>
</div>

Ice is a powerful menu bar management tool. While its primary function is hiding and showing menu bar items, it aims to cover a wide variety of additional features to make it one of the most versatile menu bar tools available.

![Banner](https://github.com/user-attachments/assets/4423085c-4e4b-4f3d-ad0f-90a217c03470)

[![Download](https://img.shields.io/badge/download-latest-brightgreen?style=flat-square)](https://github.com/jordanbaird/Ice/releases/latest)
![Platform](https://img.shields.io/badge/platform-macOS-blue?style=flat-square)
![Requirements](https://img.shields.io/badge/requirements-macOS%2014%2B-fa4e49?style=flat-square)
[![Sponsor](https://img.shields.io/badge/Sponsor%20%E2%9D%A4%EF%B8%8F-8A2BE2?style=flat-square)](https://github.com/sponsors/jordanbaird)
[![Website](https://img.shields.io/badge/Website-015FBA?style=flat-square)](https://icemenubar.app)
[![License](https://img.shields.io/github/license/jordanbaird/Ice?style=flat-square)](LICENSE)

> [!NOTE]
> Ice is currently in active development. Some features have not yet been implemented. Download the latest release [here](https://github.com/jordanbaird/Ice/releases/latest) and see the roadmap below for upcoming features.

<a href="https://www.buymeacoffee.com/jordanbaird" target="_blank">
    <img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy Me A Coffee" style="height: 60px !important;width: 217px !important;">
</a>

## Install

### Manual Installation

Download the "Ice.zip" file from the [latest release](https://github.com/jordanbaird/Ice/releases/latest) and move the unzipped app into your `Applications` folder.

### Homebrew

Install Ice using the following command:

```sh
brew install --cask jordanbaird-ice
```

## Features/Roadmap

### Menu bar item management

- [x] Hide menu bar items
- [x] "Always-hidden" menu bar section
- [x] Show hidden menu bar items when hovering over the menu bar
- [x] Show hidden menu bar items when an empty area in the menu bar is clicked
- [x] Show hidden menu bar items by scrolling or swiping in the menu bar
- [x] Automatically rehide menu bar items
- [x] Hide application menus when they overlap with shown menu bar items
- [x] Drag and drop interface to arrange individual menu bar items
- [x] Display hidden menu bar items in a separate bar (e.g. for MacBooks with the notch)
- [x] Search menu bar items
- [x] Menu bar item spacing (BETA)
- [ ] Profiles for menu bar layout
- [ ] Individual spacer items
- [ ] Menu bar item groups
- [ ] Show menu bar items when trigger conditions are met

### Menu bar appearance

- [x] Menu bar tint (solid and gradient)
- [x] Menu bar shadow
- [x] Menu bar border
- [x] Custom menu bar shapes (rounded and/or split)
- [ ] Remove background behind menu bar
- [ ] Rounded screen corners
- [ ] Different settings for light/dark mode

### Hotkeys

- [x] Toggle individual menu bar sections
- [x] Show the search panel
- [x] Enable/disable the Ice Bar
- [x] Show/hide section divider icons
- [x] Toggle application menus
- [ ] Enable/disable auto rehide
- [ ] Temporarily show individual menu bar items

### Other

- [x] Launch at login
- [x] Automatic updates
- [ ] Menu bar widgets

## Why does Ice only support macOS 14 and later?

Ice uses a number of system APIs that are available starting in macOS 14. As such, there are no plans to support earlier versions of macOS.

## Gallery

#### Show hidden menu bar items below the menu bar

![Ice Bar](https://github.com/user-attachments/assets/f1429589-6186-4e1b-8aef-592219d49b9b)

#### Drag-and-drop interface to arrange menu bar items

![Menu Bar Layout](https://github.com/user-attachments/assets/095442ba-f2d0-4bb4-9632-91e26ef8d45b)

#### Customize the menu bar's appearance

![Menu Bar Appearance](https://github.com/user-attachments/assets/8c22c185-c3d2-49bb-971e-e1fc17df04b3)

#### Menu bar item search

![Menu Bar Item Search](https://github.com/user-attachments/assets/d1a7df3a-4989-4077-a0b1-8e7d5a1ba5b8)

#### Custom menu bar item spacing

![Menu Bar Item Spacing](https://github.com/user-attachments/assets/b196aa7e-184a-4d4c-b040-502f4aae40a6)

## License

Ice is available under the [GPL-3.0 license](LICENSE).
