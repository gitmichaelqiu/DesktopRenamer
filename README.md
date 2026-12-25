<!-- v1.17.0 -->

<h1 align="center">
  <img src="./DesktopRenamer/Resources/DesktopRenamerIcon_Default.png" width="25%" alt=""/>  
  <p></p>
  <p align="center">DesktopRenamer</p>
</h1>
<h3>
<p align="center"><i>Rename Your Experiences</i></p>
</h3>

<table align="center" border="0" cellpadding="0" cellspacing="0">
  <tr>
    <td align="center">
      <img src="./DesktopRenamer/Resources/Demo/Images/DesktopRenamer_v1-6-0_Rename.png" width="300"/><br>
      <i>Rename desktop label in menubar</i>
    </td>
    <td align="center">
      <img src="./DesktopRenamer/Resources/Demo/Images/DesktopRenamer_v1-6-0_MCPreview.png" width="300"/><br>
      <i>Check the names in Mission Control</i>
    </td>
  </tr>
  <tr>
    <td align="center">
      <img src="./DesktopRenamer/Resources/Demo/Images/DesktopRenamer_v1-6-0_SLW.png" width="300"/><br>
      <i>Liquid Glass design</i>
    </td>
    <td align="center">
      <img src="./DesktopRenamer/Resources/Demo/Images/DesktopRenamer_v1-5-0_API.png" width="500"/><br>
      <i>
        Open
        <a href="https://docs.desktoprenamer.mqiu.dev/">
        <b>SpaceAPI</b>
        </a>
        to other apps
      </i>
    </td>
  </tr>
</table>

https://github.com/user-attachments/assets/2f1ad8b6-c003-4086-ae88-b0ed87ee4dd1

https://github.com/user-attachments/assets/14342066-9e8b-4f76-8633-caf45aca1893

<p align="center">
  <video src="./DesktopRenamer/Resources/Demo/Videos/RaycastBatchMove.mp4" width="100%" controls></video>
</p>

Switch desktops faster with ProMotion.

**DesktopRenamer** is a macOS menubar app that shows your **customized** name of the current desktop.

## 📦 Installation

### Direct Download

You do **NOT** have to disable *SIP*. Your macOS must be at least **macOS 13.0 Ventura**.

1. Download the package from [Releases](https://github.com/gitmichaelqiu/DesktopRenamer/releases/)
2. Drag the app to the *Applications* folder
3. All set!

### Homebrew

You can also choose to download it from Homebrew:

```bash
brew install --cask gitmichaelqiu/tap/desktoprenamer
```

### Open App

Because I do **NOT** have an Apple developer account for the app releases, you may receive alerts such as "Developer is not verified".

To resolve this, go to System Settings → the bottom of Privacy & Security → Open DesktopRenamer.

### Raycast Extension

<a href="https://www.raycast.com/michael_qiu/desktoprenamer" title="Install desktoprenamer Raycast Extension"><img src="https://www.raycast.com/michael_qiu/desktoprenamer/install_button@2x.png?v=1.1" height="64" style="height: 64px;" alt="" /></a>

### Troubleshooting

> [!NOTE]
> If this still does not work for you and you encounter issue of "DesktopRenamer can't be opened", please open your terminal and execute this line:
>
> ```bash
> codesign --force -s - /Applications/DesktopRenamer.app
> ```
>
> Thanks [@timttate](https://github.com/timttate) for finding this [thread](https://github.com/luanti-org/luanti/issues/12033) with the solution by [@animaux](https://github.com/animaux).

## 🛜 API & Apple Script

DesktopRenamer provides multiple ways to interact with it:

- [Structured SpaceAPI Guide](https://docs.desktoprenamer.mqiu.dev/api/spaceapi/structured/) documents persistent DesktopRenamer space IDs and ManagedSpaceID migration compatibility; see the [API changelog](https://docs.desktoprenamer.mqiu.dev/api/changelog/) for contract changes.
- The SpaceAPI version is available through AppleScript (`get api version`) and SpaceAPI responses, independently of the app version.

Under **Settings → General → Manage SpaceAPI Access**, apps with Read & Write
access have separate permissions for closing windows and quitting applications
and for closing Spaces. Both default to Ask. A request identifies the target
and offers Allow or Deny, with options to remember either decision. These
permissions can be changed in Settings. Unauthenticated legacy notifications
cannot perform these actions.
If a sensitive choice is remembered while access is unrestricted, the app's
general access remains set to Ask when restrictions are enabled.

You can switch on/off the API in Settings → General → Advanced.

## Creating a Space

Choose **Create Space** from the DesktopRenamer menu bar menu to request a
desktop. On macOS 27.3 and later, DesktopRenamer briefly opens Mission Control
and presses its add button on the primary display. This requires Accessibility
permission. Earlier versions use the native creation operation when available.
If creation cannot be confirmed, check the Space list before trying again.

When staging window moves in the launcher, choosing **Create Space** lets you
name the destination without creating it yet. The Space is created at the end
of its display's Space list when the staged batch is executed. If every window
assigned to that pending destination is unstaged first, no Space is created.
Press **⌘N** in the move destination submenu to choose a new Space; numbered
command badges remain available. If the submenu search has no matching Space,
the create flow pre-fills its editable name field with that search text.
Creating a Space directly from the space list still inserts it beside the
selected Space.

## Closing a Space

Choose **Close Space** in the menu bar to confirm closing the current desktop
on that display. In the launcher, open a Space's actions with **⌘K** and choose
**Close Space**. Use the up and down arrows and Return to choose an option in
the confirmation, or hold **⌘** and press the displayed number. Escape cancels.

When closing the active desktop, DesktopRenamer switches to an adjacent Space
on the same display and waits for the switch before closing the original
desktop. The last desktop on a display and fullscreen Spaces cannot be closed
this way. Restore moved windows before closing a Space that contains them.
Accessibility permission is required.

If closing fails, the confirmation shows the reason. When DesktopRenamer has
switched away from the Space, it attempts to return to it if it still exists
and the display remains on the adjacent Space. If removal is unconfirmed,
check Mission Control before trying again. Bug reports include recent close
diagnostics.

## Launcher display order

In the classic launcher, choose **Arrange Displays** to focus the space bar and enable Custom display order. Use the up and down arrows to select a display, then press **⌘⇧↑** or **⌘⇧↓** to move it in the order. Select Automatic in Settings → Spaces to return to screen-position ordering.

## Desktop order after display disconnect

When a display is connected, DesktopRenamer remembers the current desktop order. If macOS changes that order when the display is disconnected, DesktopRenamer restores it after the original display setup returns. This behavior is enabled by default and can be changed in Settings → Spaces → Space Arrangement.

## 🤝 Companion Apps

<img src="https://github.com/gitmichaelqiu/SpaceSwitcher/blob/main/SpaceSwitcher/Resources/SpaceSwitcherIcon_Default.png?raw=true" width="120"/>

[SpaceSwitcher](https://github.com/gitmichaelqiu/SpaceSwitcher) allows you to control which app and set of dock to display in each space.

## ⚠️ Issues

You are welcome to create issues/suggestions in [GitHub Issues](https://github.com/gitmichaelqiu/DesktopRenamer/issues).

If you are curious what I am doing on the project, go to the Issues page. The pinned issues are what I am focusing.

## 🙏 Acknowlegements

This app uses the following packages:

- [HotKey by @soffes](https://github.com/soffes/HotKey)
- [Sparkle by @sparkle-project](https://github.com/sparkle-project/Sparkle)

Many thanks to all of these wonderful developers!

See [Acknowledgements.pdf](https://github.com/gitmichaelqiu/DesktopRenamer/blob/main/DesktopRenamer/Resources/Acknowledgements/Acknowledgements.pdf) for licenses.

## ⭐ Support This Project

You can simply click on the **Star** to support this project for free. Thank you for your support!

<a href="https://www.star-history.com/?type=date&legend=top-left&repos=gitmichaelqiu%2FDesktopRenamer">
 <picture>
   <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=gitmichaelqiu/DesktopRenamer&type=date&theme=dark&legend=top-left&sealed_token=SlB6XMb-xB5ZOuVg9ffHN1FHBtXnXz1t6JNcX-1URygva-p2fIbnMbgA-HxOkgEk9xgjwidgyfFYFHyOv1G3KJ6Gswr_zuFvlomB2RMgNWLgKJiGxVw4mw" />
   <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/chart?repos=gitmichaelqiu/DesktopRenamer&type=date&legend=top-left&sealed_token=SlB6XMb-xB5ZOuVg9ffHN1FHBtXnXz1t6JNcX-1URygva-p2fIbnMbgA-HxOkgEk9xgjwidgyfFYFHyOv1G3KJ6Gswr_zuFvlomB2RMgNWLgKJiGxVw4mw" />
   <img alt="Star History Chart" src="https://api.star-history.com/chart?repos=gitmichaelqiu/DesktopRenamer&type=date&legend=top-left&sealed_token=SlB6XMb-xB5ZOuVg9ffHN1FHBtXnXz1t6JNcX-1URygva-p2fIbnMbgA-HxOkgEk9xgjwidgyfFYFHyOv1G3KJ6Gswr_zuFvlomB2RMgNWLgKJiGxVw4mw" />
 </picture>
</a>
