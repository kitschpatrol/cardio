# Using Cardio in an Electron app

Cardio runs in Electron's main process as it does in Node.js. Each call starts the signed `cardio-swift` executable, so there is no native module to rebuild. A packaged app needs a few extra steps. The executable can't run from inside `app.asar`, and macOS asks your app, not Cardio, for Contacts access.

The examples cover [electron-builder](https://www.electron.build/mac) and [Electron Forge](https://www.electronforge.io/guides/code-signing/code-signing-macos). Cardio's own tests don't cover Electron apps.

## 1. Ship the executable outside the archive

Node.js can't `spawn` a file inside [`app.asar`](https://www.electronjs.org/docs/latest/tutorial/asar-archives). Copy `cardio-swift` into the app's `Resources` folder instead.

With electron-builder, in `electron-builder.yml`:

```yaml
extraResources:
  - from: node_modules/@kitschpatrol/cardio/dist/cardio-swift
    to: cardio-swift
```

With Electron Forge, in `forge.config.js`:

```js
export default {
  packagerConfig: {
    extraResource: ['node_modules/@kitschpatrol/cardio/dist/cardio-swift'],
  },
}
```

## 2. Point a client at the executable

The default `cardio` client looks for the executable next to Cardio's JavaScript, which a packaged or bundled app moves. Create your own client in the main process with [`createClient`](reference.md#bundling-and-the-native-protocol):

```ts
import { createClient } from '@kitschpatrol/cardio'
import { app } from 'electron'
import path from 'node:path'
import process from 'node:process'

export const contacts = createClient(
  app.isPackaged
    ? path.join(process.resourcesPath, 'cardio-swift')
    : path.join(app.getAppPath(), 'node_modules/@kitschpatrol/cardio/dist/cardio-swift'),
)
```

Call `contacts` from the main process. A renderer can reach it through [IPC](https://www.electronjs.org/docs/latest/tutorial/ipc).

Cardio still sets up its default client when you import it, using `import.meta.url`. Some bundlers leave that undefined in CommonJS output. With esbuild, the import then throws `TypeError: Invalid URL`. Bundle the main process as ESM, or leave `@kitschpatrol/cardio` out of the bundle.

## 3. Describe why your app needs contacts

macOS asks for Contacts access on behalf of the app that starts `cardio-swift`. In a packaged app, the prompt shows your app's name and the [`NSContactsUsageDescription`](https://developer.apple.com/documentation/bundleresources/information-property-list/nscontactsusagedescription) from its `Info.plist`. Without one, the prompt may never appear.

With electron-builder:

```yaml
mac:
  extendInfo:
    NSContactsUsageDescription: Example suggests recipients from your contacts.
```

With Electron Forge:

```js
export default {
  packagerConfig: {
    extendInfo: {
      NSContactsUsageDescription: 'Example suggests recipients from your contacts.',
    },
  },
}
```

## 4. Add the Contacts entitlement

Notarized apps use the [hardened runtime](https://developer.apple.com/documentation/security/hardened-runtime), which blocks Contacts access without the [address book entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.personal-information.addressbook). Your packager re-signs `cardio-swift` with your identity and its own choice of entitlements, so give the entitlement to both your app and the executable.

electron-builder signs the app with `mac.entitlements` and everything inside it, including `cardio-swift`, with `mac.entitlementsInherit`. Add the entitlement to both files. If you don't have them yet, create `build/entitlements.mac.plist` and use it for both:

```xml
<?xml version="1.0" encoding="UTF-8" ?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
  <dict>
    <key>com.apple.security.cs.allow-jit</key>
    <true />
    <key>com.apple.security.personal-information.addressbook</key>
    <true />
  </dict>
</plist>
```

```yaml
mac:
  entitlements: build/entitlements.mac.plist
  entitlementsInherit: build/entitlements.mac.plist
```

Electron Forge signs with `@electron/osx-sign`. Its `optionsForFile` option sets entitlements per file. Entitlements you return replace the defaults for that file, so list every entitlement your app uses. The app itself is the only signed path that doesn't contain `.app/`.

```js
const addressBook = 'com.apple.security.personal-information.addressbook'

export default {
  packagerConfig: {
    osxSign: {
      optionsForFile(filePath) {
        if (filePath.endsWith('/cardio-swift')) {
          return { entitlements: [addressBook] }
        }

        if (!filePath.includes('.app/')) {
          return { entitlements: ['com.apple.security.cs.allow-jit', addressBook] }
        }
      },
    },
  },
}
```

## 5. Build for Apple silicon and macOS 15

`cardio-swift` runs on Apple silicon with macOS 15 or later. Build your app for `arm64`, and set its minimum system version to `15.0` or expect Cardio calls to fail on older systems. With electron-builder, set `mac.minimumSystemVersion`. With Electron Forge, add `LSMinimumSystemVersion` to `extendInfo`.

A universal build stops with `Detected file "Contents/Resources/cardio-swift" that's the same in both x64 and arm64 builds` unless the `x64ArchFiles` pattern matches it, such as `**/cardio-swift`. Set it under `mac` in electron-builder or `osxUniversal` in Forge's `packagerConfig`. Cardio calls still fail on Intel Macs.

## 6. Check the packaged app

1. Confirm that the executable kept the entitlement:

   ```sh
   codesign --display --entitlements - Example.app/Contents/Resources/cardio-swift
   ```

2. Open the packaged app and call `await contacts.auth()`. The prompt should name your app.
3. To see the prompt again, reset the app's permission with its bundle identifier:

   ```sh
   tccutil reset AddressBook com.example.app
   ```

Test permissions in the packaged app. An app started with `electron .` from a terminal can get the terminal's Contacts access instead of its own. Sandboxed builds, including those for the Mac App Store, are untested.
