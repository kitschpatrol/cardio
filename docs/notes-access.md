# Contact notes access

Cardio can't read or write the Notes field at the bottom of each card in Contacts. Apple restricts that field to apps it approves, and the restriction applies outside the App Store too. This page collects what we found while looking for a way around it.

## What Apple requires

On macOS 13 and later, fetching [`CNContactNoteKey`](https://developer.apple.com/documentation/contacts/cncontactnotekey) requires the [`com.apple.developer.contacts.notes`](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.contacts.notes) entitlement. Without it, the fetch fails with an `unauthorizedKeys` error.

Apple's page says you need permission "before you submit an app with this entitlement to the App Store". That suggests apps distributed elsewhere can skip the request. They can't:

- **The entitlement is a managed capability.** Only members of the paid Apple Developer Program can [request it](https://developer.apple.com/contact/request/contact-note-field), and Apple decides whether to grant it.
- **It's a restricted entitlement.** A provisioning profile must authorize it. macOS kills a process that claims the entitlement without one as soon as it launches. An [ad hoc signed command-line tool](https://developer.apple.com/forums/thread/745017) got `SIGKILL`, and an [Electron app](https://github.com/codebytere/node-mac-contacts/issues/39) crashed on launch.
- **A command-line tool has nowhere to keep a profile.** In the same forum thread, Apple's Developer Technical Support recommends wrapping the executable in an app-like bundle, as described in [Signing a daemon with a restricted entitlement](https://developer.apple.com/documentation/xcode/signing-a-daemon-with-a-restricted-entitlement).

So the published `cardio-swift` binary, a plain executable distributed through npm and Homebrew, can't have the entitlement.

## What Cardio does

Reads leave out `note`. Writes that include `note` fail with `unavailable`. Before using the field, Cardio checks whether the running process holds the entitlement. A binary that does hold it accepts `note` in writes and verifies it on read-back, but reads still don't return it. That path is untested.

## Other libraries

[node-mac-contacts](https://github.com/codebytere/node-mac-contacts) returns `note` when you list it in `extraProperties`. It runs inside the host process, so it only works in an app that has the entitlement and a profile authorizing it. When a user [couldn't read notes](https://github.com/codebytere/node-mac-contacts/issues/42), the response was the entitlement note now in its readme, which repeats Apple's App Store wording.

## Possible approaches

None of these is implemented.

- **AppleScript.** Apple's Developer Technical Support suggests scripting Contacts instead, which needs no entitlement:

  ```applescript
  tell application "Contacts"
    note of my card
  end tell
  ```

  This route triggers a second permission prompt, for controlling Contacts, and launches the Contacts app. It's slower than the Contacts framework. Before Cardio could use it, someone would need to confirm that AppleScript's person IDs match Cardio's identifiers. Cardio also couldn't verify a note it wrote this way, because its read-back goes through the framework, so a first version would be read-only.

- **Your own approved app.** A developer whose team has the capability could wrap `cardio-swift` in an app-like bundle with a provisioning profile, sign it with the entitlement, and pass its path to [`createClient`](reference.md#bundling-and-the-native-protocol). Writes to `note` would then work. Reads would need a new option, such as `notes: true`, like the existing `images` option.

- **Approval for Cardio.** Cardio's maintainer could request the capability. If Apple granted it, the binary would have to ship as an app-like bundle, which changes installation through npm and Homebrew and the [Electron guide](electron.md).
