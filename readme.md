<!-- title -->

# @kitschpatrol/cardio

<!-- /title -->

<!-- badges -->

[![NPM Package @kitschpatrol/cardio](https://img.shields.io/npm/v/@kitschpatrol/cardio.svg)](https://www.npmjs.com/package/@kitschpatrol/cardio)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/license/mit)
[![CI](https://github.com/kitschpatrol/cardio/actions/workflows/check.yml/badge.svg)](https://github.com/kitschpatrol/cardio/actions/workflows/check.yml)
[![Homebrew](https://img.shields.io/badge/Homebrew-kitschpatrol%2Ftap%2Fcardio-FBB040?logo=homebrew&logoColor=white)](https://github.com/kitschpatrol/homebrew-tap/blob/HEAD/Formula/cardio.rb)

<!-- /badges -->

<!-- short-description -->

**TypeScript library and CLI tool for managing contacts on macOS.**

<!-- /short-description -->

> [!WARNING]
>
> **Cardio is still under development. It should not be considered suitable for general use until a 1.0 release.**

## Overview

Cardio lets you search, create, edit, export, and delete contacts in your Mac's address book from the command line or through a typed TypeScript API.

The tool leverages Apple's [Contacts framework](https://developer.apple.com/documentation/contacts) via a bundled native Swift binary.

There are several projects that do similar things well, but I needed a few extra things:

- Fuzzy search across any text field associated with a contact.
- Return _all_ fields associated with a contact, including custom ones, while still providing TypeScript types for known fields.
- Bridge to the Contacts framework via a bundled CLI executable instead of a Node.js native module. (This trades a tiny bit of performance for the option to call the CLI directly from outside Node, and avoidance of `node-gyp`.)
- Group management.
- Linked contacts.
- vCard export.

## Getting started

<!-- dependencies -->

### Dependencies

- [Node.js](https://nodejs.org/) 24.16.0 or newer (specifically `^24.16.0 || >=26.3.0`)
- Supported operating systems: macOS

<!-- /dependencies -->

Cardio requires an Apple Silicon (`arm64`) Mac running macOS 15 or later.

### Installation

#### Library installation

Install the package in your project to use the TypeScript API and the `cardio` CLI.

```sh
npm install @kitschpatrol/cardio
```

#### CLI installation

Run it once with `npx`.

```sh
npx @kitschpatrol/cardio --help
```

Or install it globally with Homebrew or npm.

```sh
brew install kitschpatrol/tap/cardio
```

```sh
npm install --global @kitschpatrol/cardio
```

### Permissions

Run `cardio auth` or call `await cardio.auth()` to request access to Contacts.

macOS can grant access to the terminal or editor running Cardio. You can change that permission in **System Settings → Privacy & Security → Contacts**.

Note that for privacy reasons, Cardio can't read or write the "Notes" field shown at the bottom of each card in Contacts.app. Apple only allows approved apps to access it, even outside the App Store. See [contact notes access](docs/notes-access.md) for details.

## Usage

### Library

_If you're coming from [node-mac-contacts](https://github.com/codebytere/node-mac-contacts), see the [migration guide](docs/migration.md)._

_Electron apps need a few extra packaging and permission steps. See [Using Cardio in an Electron app](docs/electron.md)._

Find up to five contacts matching both words:

```ts
import { cardio } from '@kitschpatrol/cardio'

const matches = await cardio.search('hildaur neilsen', { limit: 5 })

for (const person of matches) {
  console.log(person.identifier, person.displayName)
}
```

To search by email, use `await cardio.search({ email: 'hildaur@example.org' })`. To list all visible contacts, use `await cardio.search()`.

### CLI

```sh
cardio search hildaur neilsen --limit 5
cardio search --email hildaur@example.org --json
```

Pass `--json` for use in scripts. Set `ID` to the `identifier` of a contact from the search results before running these examples.

```sh
cardio get "$ID"
cardio update "$ID" --set jobTitle=Director --dry-run
```

### Commands and TypeScript API

Each command links to its arguments and flags. All `cardio` methods return promises. You can pass options as the last argument.

| CLI                                                                                                         | TypeScript                            | Description                                              |
| ----------------------------------------------------------------------------------------------------------- | ------------------------------------- | -------------------------------------------------------- |
| [`cardio auth`](native/cardio-swift/readme.md#subcommand-cardio-auth)                                       | `cardio.auth()`                       | Request access and return the current status.            |
| [`cardio search "$QUERY"`](native/cardio-swift/readme.md#subcommand-cardio-search)                          | `cardio.search(query)`                | Omit the query to list all visible contacts.             |
| [`cardio get "$ID"`](native/cardio-swift/readme.md#subcommand-cardio-get)                                   | `cardio.get(id)`                      | Read one contact by identifier.                          |
| [`cardio me`](native/cardio-swift/readme.md#subcommand-cardio-me)                                           | `cardio.me()`                         | Read your own card, if set.                              |
| [`cardio create < contact.json`](native/cardio-swift/readme.md#subcommand-cardio-create)                    | `cardio.create(input)`                | Create a contact and return the saved source card.       |
| [`cardio update "$ID" < patch.json`](native/cardio-swift/readme.md#subcommand-cardio-update)                | `cardio.update(id, patch)`            | Update selected fields and return the saved source card. |
| [`cardio delete "$ID"`](native/cardio-swift/readme.md#subcommand-cardio-delete)                             | `cardio.delete(id)`                   | Delete one card without confirmation.                    |
| [`cardio export "$ID" --output card.vcf`](native/cardio-swift/readme.md#subcommand-cardio-export)           | `cardio.export(ids)`                  | Export one or more vCards as a file or `Uint8Array`.     |
| [`cardio containers`](native/cardio-swift/readme.md#subcommand-cardio-containers)                           | `cardio.containers()`                 | List the containers in your accounts.                    |
| [`cardio groups`](native/cardio-swift/readme.md#subcommand-cardio-groups)                                   | `cardio.groups()`                     | List groups.                                             |
| [`cardio groups create "$NAME"`](native/cardio-swift/readme.md#subcommand-cardio-groups-create)             | `cardio.groups.create(name)`          | Create a group.                                          |
| [`cardio groups rename "$GROUP_ID" "$NAME"`](native/cardio-swift/readme.md#subcommand-cardio-groups-rename) | `cardio.groups.rename(groupId, name)` | Rename a group.                                          |
| [`cardio groups add "$GROUP_ID" "$ID"`](native/cardio-swift/readme.md#subcommand-cardio-groups-add)         | `cardio.groups.add(groupId, id)`      | Add a contact to a group.                                |
| [`cardio groups remove "$GROUP_ID" "$ID"`](native/cardio-swift/readme.md#subcommand-cardio-groups-remove)   | `cardio.groups.remove(groupId, id)`   | Remove a contact from a group.                           |
| [`cardio groups delete "$GROUP_ID"`](native/cardio-swift/readme.md#subcommand-cardio-groups-delete)         | `cardio.groups.delete(groupId)`       | Delete a group and keep its contacts.                    |

To list a group's members, use `cardio search --group "$GROUP_ID"` or `cardio.search({ group: groupId })`.

### Editing contacts

**Changes take effect immediately and can sync to other devices.** Use `--dry-run` or `{ dryRun: true }` to validate a change without saving it.

Use `add` to append a work email address and keep the existing addresses. Replace `'ID'` with the contact's identifier to validate the edit.

```ts
import { cardio } from '@kitschpatrol/cardio'

await cardio.update(
  'ID',
  { emailAddresses: { add: [{ label: 'work', value: 'hildaur@example.org' }] } },
  { dryRun: true },
)
```

The CLI accepts the same patch as JSON on standard input. For text fields you can also use `--set "$FIELD=$VALUE"`.

If Contacts has linked several cards for one person, choose which card to edit with `cardio search --sources-of "$ID"` or `cardio.search({ sourcesOf: id })`. Pass that card's identifier with `--source` or `{ source: true }`.

See the [contact reference](docs/reference.md) for search filters, [supported fields](docs/reference.md#contact-properties), [clearing values](docs/reference.md#updating-a-card) with `clear`, and [handling errors](docs/reference.md#errors-and-exit-codes) with `CardioError`.

## Implementation notes

The TypeScript library runs the bundled [`cardio-swift` CLI](native/cardio-swift/readme.md) once per operation. You can specify a different path with [`createClient`](docs/reference.md#bundling-and-the-native-protocol).

Apple's [vCard exporter](docs/contacts.md#local-observations) can omit photos and custom fields. Keep a separate backup of your contacts.

## Maintainers

[kitschpatrol](https://github.com/kitschpatrol)

## Acknowledgments

Thanks to [Shelley Vohr](https://codebyte.re) for creating and maintaining [node-mac-contacts](https://github.com/codebytere/node-mac-contacts).

<!-- contributing -->

## Contributing

[Issues](https://github.com/kitschpatrol/cardio/issues) are welcome and appreciated.

Please open an issue to discuss changes before submitting a pull request. Unsolicited PRs are unlikely to be merged.

This repository uses [ksc](https://github.com/kitschpatrol/shared-config) to handle linting and formatting with the usual tools, plus [mdat](https://github.com/kitschpatrol/mdat) for readme placeholder expansion, [chagent](https://github.com/kitschpatrol/chagent) to maintain the [changelog](changelog.md), and [brewpub](https://github.com/kitschpatrol/brewpub) to publish the Homebrew formula.

<!-- /contributing -->

See the [development guide](docs/development.md) for building, testing, and releasing Cardio.

<!-- license -->

## License

[MIT](license.txt) © [Eric Mika](https://ericmika.com)

<!-- /license -->
