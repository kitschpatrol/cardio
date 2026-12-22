# cardio-swift

**A Swift CLI tool for reading, exporting and editing macOS Contacts, built on Apple's public Contacts framework.**

## Overview

Access your macOS contacts database via the command line.

If you're planning to access contacts from a Node.js JavaScript or TypeScript project, the [Cardio TypeScript library](https://github.com/kitschpatrol/cardio) is likely more convenient than this CLI.

## Installation

The tool is bundled as a binary with the `@kitschpatrol/cardio` NPM package.

To install globally with npm:

```sh
npm install -g @kitschpatrol/cardio
```

Or with Homebrew:

```sh
brew install kitschpatrol/tap/cardio
```

Confirm availability on your path:

```sh
cardio --help
```

## Usage

The [contact reference](../../docs/reference.md) explains identifiers, patches, fields, and exit codes. In the examples, set `ID` to a search result's identifier and `SOURCE_ID` to one from `cardio search --sources-of "$ID"`. The JSON pipelines use [jq](https://jqlang.org/).

<!-- cli-help({ command: "./dist/cardio-swift", headingLevel: 2, heading: false }) -->

### Command: `cardio`

Read and edit macOS Contacts.

Start with `cardio auth`, which asks macOS for access.

```sh
cardio search neilsen
cardio get "$ID" --json
cardio update "$ID" --set jobTitle=Director --dry-run
```

`search` finds cards by text. `get`, `update` and `delete` take one exact identifier. A unified contact merges the source cards for one person. Each source card lives in one container.

Pipe JSON to `create` or `update`, or use `--set` for text fields. Pass `--json` for scripts. Changes take effect immediately unless you use `--dry-run`.

This section lists top-level commands for `cardio`.

Usage:

```txt
cardio <subcommand>
```

| Command      | Description                                                      |
| ------------ | ---------------------------------------------------------------- |
| `search`     | Find contacts and show their standard fields.                    |
| `get`        | Show one card by its identifier.                                 |
| `me`         | Show your own card, if one is set.                               |
| `create`     | Create a card from `--set` values or JSON on stdin.              |
| `update`     | Change selected properties of one card.                          |
| `delete`     | Delete one card.                                                 |
| `export`     | Write cards as vCard data.                                       |
| `groups`     | List groups, or change them with a subcommand.                   |
| `containers` | List containers, the stores inside each account that hold cards. |
| `auth`       | Ask macOS for Contacts access and show the result.               |

| Option           | Description            |
| ---------------- | ---------------------- |
| `--version`      | Show the version.      |
| `--help`<br>`-h` | Show help information. |

_See the sections below for more information on each subcommand._

### Subcommand: `cardio search`

Find contacts and show their standard fields.

Without filters, search lists all visible unified contacts. Every filter you supply must match.

Each word must occur in a text value on the card. Search ignores case and accents, skips labels and dates, and matches phone numbers by digits. A whole contact identifier also finds its card.

`--name`, `--email` and `--phone` use Apple's lookups. Supply a word prefix in a name, a complete email address or a complete phone number.

```sh
cardio search hildaur north
cardio search --email hildaur@example.org
cardio search --name nei --organization studio
cardio search --sources-of "$ID" --container "$CONTAINER_ID"
```

Results are sorted by identifier. Missing `--id` values are skipped. `--group`, `--container` and `--sources-of` return source cards and fail if the requested group, container or contact is missing.

Each `-` takes one line of stdin in the order query, name, email, phone, organization. `--id -` takes the lines that remain, one identifier each.

Usage:

```txt
cardio search [<options>] [<query> ...]
```

| Positional Argument | Description                                                             |
| ------------------- | ----------------------------------------------------------------------- |
| `query`             | Text to find across fields, or `-` to read it from stdin. _(Optional.)_ |

| Option           | Argument    | Description                                                                                 |
| ---------------- | ----------- | ------------------------------------------------------------------------------------------- |
| `--name`         | `<name>`    | Name to look up by the start of its words, or `-` for stdin.                                |
| `--email`        | `<address>` | Whole email address to look up, or `-` for stdin.                                           |
| `--phone`        | `<number>`  | Whole phone number to look up, or `-` for stdin.                                            |
| `--organization` | `<text>`    | Text in an organization name or its phonetic spelling, or `-` for stdin.                    |
| `--id`           | `<id>`      | Only this identifier. Repeat for more, or pass `-` to read them from stdin.                 |
| `--group`        | `<id>`      | Only source cards in this group.                                                            |
| `--container`    | `<id>`      | Only source cards in this container.                                                        |
| `--sources-of`   | `<id>`      | Only the source cards behind this contact, one or several.                                  |
| `--limit`        | `<limit>`   | Return at most this many results. Must be a positive integer.                               |
| `--images`       |             | Show picture sizes. With `--json`, include base64 data in `imageData`.                      |
| `--timestamps`   |             | Show when each card was created and last changed, as `creationDate` and `modificationDate`. |
| `--source`       |             | Work with source cards instead of unified contacts.                                         |
| `--json`         |             | Print results and errors as JSON.                                                           |
| `--version`      |             | Show the version.                                                                           |
| `--help`<br>`-h` |             | Show help information.                                                                      |

### Subcommand: `cardio get`

Show one card by its identifier.

Takes an exact identifier, never search text, and fails if it is missing. For several cards, use `cardio search --id`.

Usage:

```txt
cardio get <identifier> [--images] [--timestamps] [--source] [--json]
```

| Positional Argument | Description                       |
| ------------------- | --------------------------------- |
| `identifier`        | Contact identifier. _(Required.)_ |

| Option           | Description                                                                                 |
| ---------------- | ------------------------------------------------------------------------------------------- |
| `--images`       | Show picture sizes. With `--json`, include base64 data in `imageData`.                      |
| `--timestamps`   | Show when each card was created and last changed, as `creationDate` and `modificationDate`. |
| `--source`       | Work with source cards instead of unified contacts.                                         |
| `--json`         | Print results and errors as JSON.                                                           |
| `--version`      | Show the version.                                                                           |
| `--help`<br>`-h` | Show help information.                                                                      |

### Subcommand: `cardio me`

Show your own card, if one is set.

With `--json`, an unset Me card is `null`.

Usage:

```txt
cardio me [--images] [--timestamps] [--json]
```

| Option           | Description                                                                                 |
| ---------------- | ------------------------------------------------------------------------------------------- |
| `--images`       | Show picture sizes. With `--json`, include base64 data in `imageData`.                      |
| `--timestamps`   | Show when each card was created and last changed, as `creationDate` and `modificationDate`. |
| `--json`         | Print results and errors as JSON.                                                           |
| `--version`      | Show the version.                                                                           |
| `--help`<br>`-h` | Show help information.                                                                      |

### Subcommand: `cardio create`

Create a card from `--set` values or JSON on stdin.

```sh
cardio create --set givenName=Hildaur --set familyName=Neilsen --dry-run
cardio create --container "$CONTAINER_ID" --dry-run < contact.json
```

Remove `--dry-run` to save and print the new source card.

Usage:

```txt
cardio create [--set <field=value> ...] [--container <id>] [--dry-run] [--json]
```

| Option           | Argument        | Description                                                                     |
| ---------------- | --------------- | ------------------------------------------------------------------------------- |
| `--set`          | `<field=value>` | Set a text property. Repeat for more. Without it, stdin supplies a JSON object. |
| `--container`    | `<id>`          | Container for the new card. Defaults to the default container.                  |
| `--dry-run`      |                 | Validate without saving.                                                        |
| `--json`         |                 | Print results and errors as JSON.                                               |
| `--version`      |                 | Show the version.                                                               |
| `--help`<br>`-h` |                 | Show help information.                                                          |

### Subcommand: `cardio update`

Change selected properties of one card.

```sh
cardio update "$ID" --set organizationName="Studio North" \
  --set jobTitle=Director --dry-run
```

To relabel an email address with `jq`, set `$VALUE_ID` to the address's value ID from `cardio get "$SOURCE_ID" --source`.

```sh
jq -n --arg id "$VALUE_ID" \
  '{emailAddresses: {update: [{identifier: $id, label: "work"}]}}' \
  | cardio update "$SOURCE_ID" --source --dry-run
```

Remove `--dry-run` to save and print the updated source card.

Usage:

```txt
cardio update <identifier> [--set <field=value> ...] [--source] [--dry-run] [--json]
```

| Positional Argument | Description                       |
| ------------------- | --------------------------------- |
| `identifier`        | Contact identifier. _(Required.)_ |

| Option           | Argument        | Description                                                                     |
| ---------------- | --------------- | ------------------------------------------------------------------------------- |
| `--set`          | `<field=value>` | Set a text property. Repeat for more. Without it, stdin supplies a JSON object. |
| `--source`       |                 | Work with source cards instead of unified contacts.                             |
| `--dry-run`      |                 | Validate without saving.                                                        |
| `--json`         |                 | Print results and errors as JSON.                                               |
| `--version`      |                 | Show the version.                                                               |
| `--help`<br>`-h` |                 | Show help information.                                                          |

### Subcommand: `cardio delete`

Delete one card.

Deletes at once, without asking. Rehearse with `--dry-run`. A unified contact with several source cards is refused. Delete one of them with `--source`.

Usage:

```txt
cardio delete <identifier> [--source] [--dry-run] [--json]
```

| Positional Argument | Description                       |
| ------------------- | --------------------------------- |
| `identifier`        | Contact identifier. _(Required.)_ |

| Option           | Description                                         |
| ---------------- | --------------------------------------------------- |
| `--source`       | Work with source cards instead of unified contacts. |
| `--dry-run`      | Validate without saving.                            |
| `--json`         | Print results and errors as JSON.                   |
| `--version`      | Show the version.                                   |
| `--help`<br>`-h` | Show help information.                              |

### Subcommand: `cardio export`

Write cards as vCard data.

```sh
cardio export "$FIRST_ID" "$SECOND_ID" --output cards.vcf
```

Use a new file or pipe stdout to another command. Cardio refuses to print vCard data to a terminal. Apple chooses the vCard version and properties, so exports can omit data.

Usage:

```txt
cardio export <identifiers> ... [--source] [--output <output>] [--json]
```

| Positional Argument | Description                                                        |
| ------------------- | ------------------------------------------------------------------ |
| `identifiers`       | Identifiers, or `-` to read one per line from stdin. _(Required.)_ |

| Option           | Argument   | Description                                                   |
| ---------------- | ---------- | ------------------------------------------------------------- |
| `--source`       |            | Work with source cards instead of unified contacts.           |
| `--output`       | `<output>` | Write to a new file. Omit this option or pass `-` for stdout. |
| `--json`         |            | Report errors as JSON.                                        |
| `--version`      |            | Show the version.                                             |
| `--help`<br>`-h` |            | Show help information.                                        |

### Subcommand: `cardio groups`

List groups, or change them with a subcommand.

A group belongs to one container and holds source cards from it. List its members with `cardio search --group "$GROUP_ID"`.

This section lists top-level commands for `cardio groups`.

Usage:

```txt
cardio groups [--json]
cardio groups <subcommand>
```

| Command  | Description                                     |
| -------- | ----------------------------------------------- |
| `create` | Create a group.                                 |
| `rename` | Rename a group.                                 |
| `delete` | Delete a group and keep its cards.              |
| `add`    | Add a card to a group in the same container.    |
| `remove` | Remove a card from a group without deleting it. |

| Option           | Description                       |
| ---------------- | --------------------------------- |
| `--json`         | Print results and errors as JSON. |
| `--version`      | Show the version.                 |
| `--help`<br>`-h` | Show help information.            |

_See the sections below for more information on each subcommand._

### Subcommand: `cardio groups create`

Create a group.

Usage:

```txt
cardio groups create <name> [--container <id>] [--dry-run] [--json]
```

| Positional Argument | Description                                       |
| ------------------- | ------------------------------------------------- |
| `name`              | Name, or `-` to read it from stdin. _(Required.)_ |

| Option           | Argument | Description                                                     |
| ---------------- | -------- | --------------------------------------------------------------- |
| `--container`    | `<id>`   | Container for the new group. Defaults to the default container. |
| `--dry-run`      |          | Validate without saving.                                        |
| `--json`         |          | Print results and errors as JSON.                               |
| `--version`      |          | Show the version.                                               |
| `--help`<br>`-h` |          | Show help information.                                          |

### Subcommand: `cardio groups rename`

Rename a group.

Usage:

```txt
cardio groups rename <group> <name> [--dry-run] [--json]
```

| Positional Argument | Description                                           |
| ------------------- | ----------------------------------------------------- |
| `group`             | Group identifier. _(Required.)_                       |
| `name`              | New name, or `-` to read it from stdin. _(Required.)_ |

| Option           | Description                       |
| ---------------- | --------------------------------- |
| `--dry-run`      | Validate without saving.          |
| `--json`         | Print results and errors as JSON. |
| `--version`      | Show the version.                 |
| `--help`<br>`-h` | Show help information.            |

### Subcommand: `cardio groups delete`

Delete a group and keep its cards.

Usage:

```txt
cardio groups delete <group> [--dry-run] [--json]
```

| Positional Argument | Description                     |
| ------------------- | ------------------------------- |
| `group`             | Group identifier. _(Required.)_ |

| Option           | Description                       |
| ---------------- | --------------------------------- |
| `--dry-run`      | Validate without saving.          |
| `--json`         | Print results and errors as JSON. |
| `--version`      | Show the version.                 |
| `--help`<br>`-h` | Show help information.            |

### Subcommand: `cardio groups add`

Add a card to a group in the same container.

Usage:

```txt
cardio groups add <group> <contact> [--source] [--dry-run] [--json]
```

| Positional Argument | Description                       |
| ------------------- | --------------------------------- |
| `group`             | Group identifier. _(Required.)_   |
| `contact`           | Contact identifier. _(Required.)_ |

| Option           | Description                                         |
| ---------------- | --------------------------------------------------- |
| `--source`       | Work with source cards instead of unified contacts. |
| `--dry-run`      | Validate without saving.                            |
| `--json`         | Print results and errors as JSON.                   |
| `--version`      | Show the version.                                   |
| `--help`<br>`-h` | Show help information.                              |

### Subcommand: `cardio groups remove`

Remove a card from a group without deleting it.

Usage:

```txt
cardio groups remove <group> <contact> [--source] [--dry-run] [--json]
```

| Positional Argument | Description                       |
| ------------------- | --------------------------------- |
| `group`             | Group identifier. _(Required.)_   |
| `contact`           | Contact identifier. _(Required.)_ |

| Option           | Description                                         |
| ---------------- | --------------------------------------------------- |
| `--source`       | Work with source cards instead of unified contacts. |
| `--dry-run`      | Validate without saving.                            |
| `--json`         | Print results and errors as JSON.                   |
| `--version`      | Show the version.                                   |
| `--help`<br>`-h` | Show help information.                              |

### Subcommand: `cardio containers`

List containers, the stores inside each account that hold cards.

Usage:

```txt
cardio containers [--json]
```

| Option           | Description                       |
| ---------------- | --------------------------------- |
| `--json`         | Print results and errors as JSON. |
| `--version`      | Show the version.                 |
| `--help`<br>`-h` | Show help information.            |

### Subcommand: `cardio auth`

Ask macOS for Contacts access and show the result.

macOS prompts only while access is undetermined. Once you have answered, this reports that answer. Change it in System Settings > Privacy & Security > Contacts.

Usage:

```txt
cardio auth [--json]
```

| Option           | Description                       |
| ---------------- | --------------------------------- |
| `--json`         | Print results and errors as JSON. |
| `--version`      | Show the version.                 |
| `--help`<br>`-h` | Show help information.            |

<!-- /cli-help -->

## Examples

### Find a card

Every word must appear in a [searchable field](../../docs/reference.md#search-filters). Words can match different fields on the same card. Use `jq` to select just the email addresses from the JSON results.

```sh
cardio search neilsen
cardio search hildaur north --json | jq '.[].emailAddresses'
```

For a debug build, run this command from `native/cardio-swift` after granting Contacts access to the host application.

```sh
swift run cardio-swift search neilsen
```

### Narrow a search

Combine filters to narrow the results. Use `cardio groups` and `cardio containers` to find the identifiers for `GROUP_ID` and `CONTAINER_ID`.

```sh
cardio search --email hildaur@example.org
cardio search --name nei --organization studio
cardio search --group "$GROUP_ID"
cardio search --sources-of "$ID" --container "$CONTAINER_ID" --json
```

### Read, edit and delete one card

`get`, `update`, and `delete` take one exact identifier. For `create` and `update`, use `--set` for text fields or pipe a [JSON object](../../docs/reference.md#creating-a-card) on standard input. The write examples validate changes without saving them.

```sh
cardio get "$ID" --json
cardio update "$SOURCE_ID" --source --set jobTitle=Director --dry-run
cardio create --container "$CONTAINER_ID" --dry-run < contact.json
cardio delete "$SOURCE_ID" --source --dry-run
```

### Save a picture

This writes the stored bytes to `photo` only when the card has a picture. The image format can vary. Choose an unused filename to avoid overwriting a file.

```sh
if picture=$(cardio get "$ID" --images --json | jq -er '.imageData // empty'); then
  printf '%s' "$picture" | base64 --decode > photo
fi
```

### Keep a value out of the process list

A lone `-` reads [supported search values and identifier lists](../../docs/reference.md#scripting) from standard input. The first example uses an email address stored in `EMAIL`. The second keeps both searches in the source view.

```sh
printf '%s\n' "$EMAIL" | cardio search --email - --json
cardio search neilsen --source --json | jq -r '.[].identifier' | cardio search --id - --source --json
```

<!-- license -->

## License

[MIT](license.txt) © [Eric Mika](https://ericmika.com)

<!-- /license -->
