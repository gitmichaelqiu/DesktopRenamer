<!-- v1.6.1 -->
<!-- Remember to put Move Window demo here -->
<!-- And the promotion video -->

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

You do **NOT** have to disable *SIP* or things like that. Your macOS must be at least **macOS 13.0 Ventura**. All you need to do is:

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

## Settings Transfer

Use Settings → General → Settings Transfer to export preferences and custom space names to a versioned JSON file, or import a file to restore them. The import previews how many custom space names can be matched and asks for confirmation before applying settings. SpaceAPI settings, usage history, operating-system permissions, and display-specific label positions are excluded. Space names match by their persistent SpaceAPI ID when possible, with display and desktop position used when importing onto another Mac.

## 🛜 API & Apple Script

DesktopRenamer provides multiple ways to interact with it:

- [Structured SpaceAPI Guide](https://docs.desktoprenamer.mqiu.dev/api/spaceapi/structured/) documents persistent DesktopRenamer space IDs and ManagedSpaceID migration compatibility; see the [API changelog](https://docs.desktoprenamer.mqiu.dev/api/changelog/) for contract changes.
- The SpaceAPI version is available through AppleScript (`get api version`) and SpaceAPI responses, independently of the app version.

Clients that only need read access can add `"requestedAccess": "read"` to their JSON-RPC request. The first-approval prompt then offers **Read Only** and **Don’t Allow**, without a **Read & Write** option. Omit the field or use `"write"` when the client may need write operations. SpaceAPI still checks each method’s required access.

You can switch on/off the API in Settings → Advanced.

## Space Locking

When enabled in Settings → Switch, unlocking a space automatically restores the windows moved away by its lock. The existing “Restore windows moved by lock” action remains available to restore the full queue manually.

## Launcher

Focus the space bar with Tab, then press Return to switch to the selected space. Press Cmd+K or choose **Actions** to open that space’s action menu. Cmd+R renames the selected space. For regular spaces, the menu also provides Move Window, Lock/Unlock Space, Restore Moved Windows, and Move Space Up/Down. Full-screen spaces only offer reordering. In the menu, Option+Return moves the previously active window to the selected space; Cmd+L toggles its lock, Cmd+Z restores moved windows, and Cmd+Shift+Up/Down reorders it.

Press Cmd+Shift+K to open Launcher Options. This menu includes the label controls, Reload Space Labels, and the unified launcher mode toggle.

## HUD Messages

Use Settings → General → Show HUD to turn action progress and result messages on or off. When enabled, choose **Customize HUD messages** to toggle progress, information, success, warning, and error messages individually. **Reset to Defaults** restores all message types. Disabling HUD messages does not disable the actions themselves.

## Batch Window Actions

When a batch operation skips one or more actions, the HUD shows the completed and skipped counts. Select its info button to see which app or window and action failed. The button appears only when a batch has failures.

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
