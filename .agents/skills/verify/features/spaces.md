# Spaces and desktop names

## Sub-features

- View detected displays and their desktop rows.
- Choose automatic or custom display order.
- Name a desktop and lock its current identity.

## How to get to it (user POV)

Open DesktopRenamer Settings from the menu-bar app and select Spaces in the sidebar.

## Driving it with Computer Use

Read a fresh accessibility tree, select the row named Spaces, and read the refreshed tree. The page should expose Display Arrangement, the Automatic and Custom tabs, Space Arrangement options, a display heading, desktop rows, editable name fields, and lock buttons. Check the current names and order without changing them.

The visible end state is a display heading followed by the detected desktop rows and their current names. A rename or ordering change needs a separate user-approved journey and should verify the persisted value after reopening the page.

## Gotchas

The rows depend on the Mac's connected displays and current Spaces. A full-screen app Space can appear differently from an ordinary desktop. Never create, close, rename, or reorder a Space just to satisfy this journey.
