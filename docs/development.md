# Developing Cardio

## Building

Start with the [Mac and Node.js requirements](../readme.md#dependencies). Use the pnpm version pinned in [package.json](../package.json) and Swift 6.1 or later with the macOS 15 SDK or newer. The first Swift build resolves [Swift Argument Parser](https://github.com/apple/swift-argument-parser).

From the repository root, install dependencies and build with an ad hoc signature for local use.

```sh
pnpm install --frozen-lockfile
CARDIO_CODESIGN_IDENTITY=- pnpm build
./dist/cardio-swift --help
```

`pnpm build` bundles the TypeScript library, [builds and signs the CLI](../native/cardio-swift/build.sh), and runs Publint. Without an override, the signing step expects the maintainer's Developer ID certificate. To try the local build in another project, run `pnpm pack` in the repository root, then install the resulting `.tgz` file in that project.

The [native readme](../native/cardio-swift/readme.md#usage) gets its command tables and examples from the built executable's help. Change the help in [CardioCLI](../native/cardio-swift/Sources/CardioCLI), then rebuild and regenerate it.

```sh
CARDIO_CODESIGN_IDENTITY=- pnpm run build:2-native
pnpm exec mdat ./native/cardio-swift/readme.md
pnpm exec mdat check ./native/cardio-swift/readme.md
```

If you add or rename a command, update the [command and method table](../readme.md#commands-and-typescript-api) as well.

## Testing

These checks run without access to your address book. The tests use synthetic contacts and require [jq](https://jqlang.org/) for the shell pipelines.

| Command              | What it checks                                                                                                 |
| -------------------- | -------------------------------------------------------------------------------------------------------------- |
| `pnpm test`          | Swift tests against an in-memory store, then Vitest against a fixture executable and a stand-in child process. |
| `pnpm test:coverage` | The same tests with a coverage report and thresholds for the TypeScript library.                               |
| `pnpm lint`          | Rebuilds the project, runs the shared checks, and verifies the generated CLI help.                             |

Set `CARDIO_CODESIGN_IDENTITY=-` for `pnpm lint` and `pnpm fix` if you're signing ad hoc. Both commands rebuild the package.

### Live checks

Both [live checks](../scripts/live.ts) use the built package and can prompt for access. Run `pnpm build` with your chosen signing identity first.

`pnpm live:read` compares `contacts.auth()` with the result of running the CLI directly from the same Node.js process. With access, it queries contacts, groups, the Me card, and containers. It prints the authorization state and account types without printing contact details. Without access, it checks that both clients report the refusal.

**Only run `pnpm live:write "$CONTAINER_ID"` on a disposable local account.** Choose a container with `type` equal to `local` from `./dist/cardio-swift containers --json`. The script requires full access and refuses to run when `CI` is set. It creates a uniquely marked card and group, checks ownership and linking, relabels an email address, sets, replaces, and clears a picture, and tests group membership. It attempts cleanup by source and group ID and verifies each deletion.

Keep the printed marker and identifiers. If interrupted, inspect those records in the named local account. Check for linked cards and confirm the marker before manually removing the test card or group. Never delete by list position or retry a failed create blindly.

## Releasing

The [release script](../package.json) runs Bumpp and Chagent to bump the version and update the [changelog](../changelog.md). It then builds and signs the binary, notarizes it with Apple, publishes the package to npm, and runs Brewpub to update the Homebrew tap. The [GitHub release workflow](../.github/workflows/github-release.yml) runs separately on a version tag.

Before running `pnpm release`, use a Developer ID Application identity and make sure you have npm publishing access, the 1Password CLI configured for `op item get npm --otp`, and write access to the tap. An ad hoc signature won't work for release.

`pnpm notarize` reads credentials from a Keychain profile named `notarytool`. To create the profile, supply your Apple ID and team ID, then enter the app-specific password at the prompt.

```sh
xcrun notarytool store-credentials notarytool --apple-id "$APPLE_ID_EMAIL" --team-id "$TEAM_ID"
```

The [build script](../native/cardio-swift/build.sh) enables the hardened runtime and requests a secure timestamp when signing with Developer ID. The [notarization script](../native/cardio-swift/notarize.sh) submits a ZIP archive of the executable and checks for acceptance. Apple [doesn't support stapling a ticket to a standalone executable](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow), so Gatekeeper looks up the ticket online.

Once the npm package and Homebrew formula are public, remove the `npm: false` and `homebrew: false` options from the [README](../readme.md) badges, refresh the installation instructions, and run `pnpm exec mdat readme.md`.
