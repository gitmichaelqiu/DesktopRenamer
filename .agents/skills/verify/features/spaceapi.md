# SpaceAPI access

## Sub-features

- Enable or disable the local SpaceAPI service.
- Inspect the access-management entry point.
- Verify local API contract behavior with the repository's contract tests.

## How to get to it (user POV)

Open DesktopRenamer Settings, select General, and find the Advanced section with Enable SpaceAPI and Manage SpaceAPI access.

## Driving it with Computer Use

Read the current toggle value without changing it. If the change is to access management, open Manage only when the task authorizes inspecting the local access list, then capture the visible result and close the sheet without editing entries. For API contract changes, also run the documented Foundation contract harness.

## Gotchas

SpaceAPI access is local to the Mac. The UI toggle and access list are user state. Never enable the service, grant access, revoke a client, or reset permissions as part of a read-only verification journey.
