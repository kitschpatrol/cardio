# Cardio reference

See the [command and method list](../readme.md#commands-and-typescript-api) for a quick overview and the [CLI help](../native/cardio-swift/readme.md#usage) for every argument and flag.

## Permissions

Only `cardio auth` and `cardio.auth()` request access. They return one of `undetermined`, `authorized`, `limited`, `restricted`, `denied`, or `unknown`. A successful `auth` call reports the status even if access was denied. Other operations, including dry runs, require `authorized` or `limited`. With limited access, Cardio can only see the contacts macOS makes available to the host application.

If you don't see a prompt, check **System Settings → Privacy & Security → Contacts**. Terminal, an editor, and a Node.js launcher can have different permissions. Other tools launched from the same host can share its access. A packaged app such as an [Electron app](electron.md#3-describe-why-your-app-needs-contacts) needs its own usage description.

## Search filters

`cardio search` and `cardio.search()` return all visible [unified contacts](#linked-contacts-and-groups) by default. Each filter narrows the results. For example, `cardio search portland --organization studio` is equivalent to `cardio.search('portland', { organization: 'studio' })`.

| CLI                                  | TypeScript                         | Matches                                                         |
| ------------------------------------ | ---------------------------------- | --------------------------------------------------------------- |
| `cardio search hildaur north`        | `cardio.search('hildaur north')`   | Every word somewhere on the card, e.g. Hildaur at Studio North. |
| `--name nei`                         | `{ name: 'nei' }`                  | The beginning of a word in a name, e.g. Neilsen.                |
| `--email hildaur@example.org`        | `{ email: 'hildaur@example.org' }` | A complete email address, ignoring case.                        |
| `--phone 2025550101`                 | `{ phone: '2025550101' }`          | A complete phone number, ignoring formatting.                   |
| `--organization studio`              | `{ organization: 'studio' }`       | Text in the organization name or its phonetic spelling.         |
| `--id "$FIRST_ID" --id "$SECOND_ID"` | `{ ids: [firstId, secondId] }`     | Any listed identifier. Duplicates and missing IDs drop out.     |
| `--source`                           | `{ source: true }`                 | Individual source cards, including linked ones.                 |
| `--group "$GROUP_ID"`                | `{ group: groupId }`               | Source cards in a group.                                        |
| `--container "$CONTAINER_ID"`        | `{ container: containerId }`       | Source cards in one container.                                  |
| `--sources-of "$ID"`                 | `{ sourcesOf: contactId }`         | The source cards behind a unified contact.                      |

Free text ignores case and accents. Each word can match part of a different value on the card. Cardio searches names, organizations, departments, job titles, email addresses, phone numbers, URLs, postal addresses, profiles, instant message addresses, and related names. It skips labels, value identifiers, dates, and contact types. A full contact identifier also finds its card. Use `--id` or `ids` to match identifiers alone.

Apple handles name, email, and phone lookups. Phone matches can depend on the system's handling of country codes. For part of an address or number, use free text. A query like `202-555` matches the digits in `(202) 555-0101`. Cardio tries this digit comparison for terms with at least three digits and only spaces, `+`, `-`, parentheses, or periods as separators.

Results sort by identifier before Cardio applies `--limit 5` or `{ limit: 5 }`. The limit must be a positive integer. Omit unused text filters. Blank search text and blank text filters are invalid.

An empty ID list or a search with no matches returns `[]` in JSON and TypeScript. Cardio validates `--group`, `--container`, and `--sources-of` even with an empty ID list. Each raises a `missing` error if the specified group, container, or contact doesn't exist. A missing identifier in `get` also raises an error. If you haven't set a Me card, `me` returns `null` in JSON and `undefined` in TypeScript.

## Linked contacts and groups

A **unified contact** combines the visible cards for one person or organization. A **source card** belongs to one container in one account. Both have an `identifier` and a `kind` (`unified` or `source`). A source card also has a `containerIdentifier`. Identifiers are local to the address book.

In the unified view, looking up a source identifier can return a contact with a different identifier. Updates, deletions, and membership changes targeting a unified contact require exactly one visible source card. If several cards are linked, inspect the results of `--sources-of` and set `SOURCE_ID` to the identifier of the card you want to change.

```sh
cardio containers
cardio search --sources-of "$ID" --json
cardio get "$SOURCE_ID" --source --json
cardio update "$SOURCE_ID" --source --set organizationName='Studio North' --dry-run
```

In TypeScript, use `cardio.search({ sourcesOf: contactId })` and `cardio.get(sourceId, { source: true })`. You can narrow the search with `container`. Use `source: true` for edits to that card even if the unified contact has the same identifier.

New contacts and groups use the default container unless you specify `--container "$CONTAINER_ID"` or `{ container: containerId }`. Check `isDefault` in `cardio.containers()` to see which account that is. Changes to synced accounts can propagate to other devices.

A group can only contain cards from its own container. Use `cardio.search({ group: groupId })` to list its members. Adding an existing member or removing an absent one returns `{ changed: false }`. Deleting a group leaves its members' cards intact.

## Contact properties

`search`, `get`, and `me` return each card's standard fields. Missing top-level text fields and birthdays are `null` in JSON and `undefined` in TypeScript. A top-level text field is never an empty string. Empty collections are `[]`. Picture data requires [an explicit request](#pictures-and-vcards). Custom labels are supported, and unknown property names are rejected.

The [TypeScript definitions](../src/model.ts) include `Contact`, `SavedContact`, `CreateInput`, and `Patch`, plus `DateComponents`, `PostalAddress`, `SocialProfile`, and `InstantMessageAddress` for the values inside a card. `Card<O>` is what `get` and `search` return for the options `O`, such as `Card<{ images: true }>`. You can set the following properties when creating or updating a card.

| Properties                                                                                            | Values                                                                                                                                |
| ----------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------- |
| `contactType`                                                                                         | `person` or `organization`                                                                                                            |
| `namePrefix`, `givenName`, `middleName`, `familyName`, `nameSuffix`, `previousFamilyName`, `nickname` | Strings                                                                                                                               |
| `phoneticGivenName`, `phoneticMiddleName`, `phoneticFamilyName`, `phoneticOrganizationName`           | Strings                                                                                                                               |
| `organizationName`, `departmentName`, `jobTitle`                                                      | Strings                                                                                                                               |
| `birthday`                                                                                            | Gregorian date with `month`, `day`, and optional `year`                                                                               |
| `dates`                                                                                               | Labeled Gregorian dates                                                                                                               |
| `phoneNumbers`, `emailAddresses`, `urlAddresses`, `contactRelations`                                  | Labeled strings                                                                                                                       |
| `postalAddresses`                                                                                     | Labeled objects with `street`, `subLocality`, `city`, `subAdministrativeArea`, `state`, `postalCode`, `country`, and `isoCountryCode` |
| `socialProfiles`                                                                                      | Labeled objects with `service`, `username`, `urlString`, and `userIdentifier`                                                         |
| `instantMessageAddresses`                                                                             | Labeled objects with `service` and `username`                                                                                         |
| `imageData`                                                                                           | Base64 in JSON, `Uint8Array` in TypeScript                                                                                            |

Use nonempty strings for text fields. Dates require a valid month and day and accept years from 1 to 9999. Cardio accepts February 29 without a year. Dates stored by other apps may lack any component. Postal addresses and social profiles need at least one nonempty component. Instant message addresses require both `service` and `username`.

`displayName`, `imageDataAvailable`, `nonGregorianBirthday`, `kind`, and identifiers are read-only. A non-Gregorian birthday can include the calendar, era, and leap month. The bundled binary omits `note` on reads and rejects writes to it with `unavailable`. See [contact notes access](notes-access.md).

Each postal address you read also has a read-only `formatted` string next to its `value`. Apple lays it out as a mailing address for the address's `isoCountryCode`, or for the system region if the address has none, with `\n` between lines. Leave `formatted` out of writes.

## Creating a card

Use `--set` once per text field or supply a nonempty JSON object on standard input. For both `create` and `update`, any `--set` option makes the CLI ignore standard input. Use arrays for labeled values on creation.

```sh
cardio create --container "$CONTAINER_ID" --dry-run << 'JSON'
{
  "givenName": "Hildaur",
  "familyName": "Neilsen",
  "birthday": { "day": 29, "month": 2 },
  "emailAddresses": [{ "label": "work", "value": "hildaur@example.org" }]
}
JSON
```

Pass the same object to `cardio.create(input, { container: containerId, dryRun: true })`. Every contact and group write supports `--dry-run` or `{ dryRun: true }`. A successful dry run returns `{ dryRun: true }` in JSON or TypeScript. It validates the request without saving, so the account can still refuse the actual change. A successful create or update returns the saved source card.

## Updating a card

Omit fields to leave them unchanged. Set a new string or date directly. Use `clear` from `@kitschpatrol/cardio` or `{"operation":"clear"}` in JSON to remove an optional scalar or picture. Cardio rejects empty patches, `null`, explicit `undefined` values, and unsupported fields.

### Labeled values

Each email address, phone number, or other labeled value has its own `identifier`. To change one entry, use its **value identifier** from the source card. Labels and values can repeat.

| Operation | Effect                                                            |
| --------- | ----------------------------------------------------------------- |
| `add`     | Append entries with a `value` and optional `label`.               |
| `update`  | Change the label, value, or both for each entry by identifier.    |
| `remove`  | Remove the entries with the listed identifiers.                   |
| `replace` | Rebuild the entire collection. Use `{ replace: [] }` to empty it. |

`add`, `update`, and `remove` each take a nonempty array. You can combine these operations, but each existing identifier can appear only once. A stale value identifier produces `conflict`. Use `replace` alone, since it can change every identifier. When updating a structured value like a postal address, include all components you want to keep.

The built-in labels you can write are `home`, `work`, `other`, `mobile`, `main`, and `iPhone`. Use `{ custom: 'Studio desk' }` for a custom label, or `'none'` to remove a label. You can omit the label on new entries. On read, `label` contains the native string and `localizedLabel` is for display. Both properties are absent on unlabeled entries.

This example checks that a single source card and email address match before changing the label and clearing the birthday. The dry run leaves the card untouched.

```ts
import { cardio, clear } from '@kitschpatrol/cardio'

const email = 'hildaur@example.org'
const cards = await cardio.search({ email, source: true })
const [card] = cards
if (card && cards.length === 1) {
  const matches = card.emailAddresses.filter(({ value }) => value.toLowerCase() === email)
  const [entry] = matches
  if (entry && matches.length === 1) {
    await cardio.update(
      card.identifier,
      {
        birthday: clear,
        emailAddresses: {
          update: [{ identifier: entry.identifier, label: { custom: 'Studio desk' } }],
        },
      },
      { dryRun: true, source: true },
    )
  }
}
```

For the equivalent CLI command, use the email address's `identifier` from `cardio get "$SOURCE_ID" --source --json` as `$VALUE_ID`.

```sh
cardio update "$SOURCE_ID" --source --dry-run << JSON
{
  "birthday": { "operation": "clear" },
  "emailAddresses": {
    "update": [{ "identifier": "$VALUE_ID", "label": { "custom": "Studio desk" } }]
  }
}
JSON
```

## Pictures and vCards

Pass `--images --json` or `{ images: true }` to `search`, `get`, or `me` to include `imageData`. Without a picture the value is `null` in JSON and `undefined` in TypeScript. Without `--json`, the CLI shows the picture's size in bytes. To [save a picture](../native/cardio-swift/readme.md#save-a-picture), decode the base64 string only when present. An account may re-encode a picture when saving it.

```sh
cardio export "$FIRST_ID" "$SECOND_ID" --output selected.vcf
```

`cardio.export([id])` returns vCard bytes as a `Uint8Array`. Supply at least one identifier. Export preserves the input order and fails if any identifier is missing. Use `--source` or `{ source: true }` to export individual source cards. The CLI writes to standard output by default or with `--output -`. It refuses to print vCard data to a terminal. `--output FILE` requires a new file, while shell redirection can overwrite an existing file.

**vCard export can lose data.** Apple chooses the version and properties. In [local tests](contacts.md#local-observations), macOS 15.6.1 produced vCard 3.0 from both 3.0 and 4.0 input and dropped photos and a custom property. Keep the original files for archival use. Cardio doesn't import vCards.

## Creation and modification dates

Pass `--timestamps` or `{ timestamps: true }` to `search`, `get`, or `me` to include `creationDate` and `modificationDate`. They are ISO 8601 times in UTC in JSON and `Date` objects in TypeScript. Both are read-only.

The Contacts framework doesn't expose these dates, so Cardio reads them from Apple's deprecated AddressBook framework. A unified contact reports the earliest creation and the latest modification among its linked cards, and a source card reports its own. A card that AddressBook doesn't know has `null` in JSON and `undefined` in TypeScript. If AddressBook doesn't open, the read fails with `unavailable`. In local tests, dates added under a second to a search of about 1,000 contacts.

## Scripting

Use `--json` for scripts. The CLI writes one JSON value to standard output and errors to standard error. For `export`, `--json` applies only to errors. Check the exit status even when you receive output.

To keep contact values out of Cardio's command-line arguments, pipe JSON to `create` or `update`. Use a lone `-` for the whole search query, a name, an email address, a phone number, an organization, a group name, or a list of identifiers. Individual identifiers such as the target of `update` still appear in the argument list.

```sh
printf '%s\n' "$EMAIL" | cardio search --email - --json
cardio search neilsen --json | jq -r '.[].identifier' | cardio search --id - --json
```

For each `-` in `search`, supply one line in the order query, name, email, phone, organization. Skip values passed directly on the command line. Use `--id -` once to read the remaining lines, one identifier per line. `cardio export -` also accepts one identifier per line.

### Errors and exit codes

With `--json`, Cardio writes an error on one line of standard error. For example, `cardio get` with an unknown identifier produces this error, shown here with indentation.

```json
{
  "version": 1,
  "error": {
    "code": "missing",
    "message": "Identifier missing. Try cardio search --source.",
    "paths": []
  }
}
```

| Exit | Codes                                                           |
| ---- | --------------------------------------------------------------- |
| 0    | Success including an empty search                               |
| 1    | `unexpected`, including output that can't be written            |
| 2    | `invalidInput`, `unsupportedField`                              |
| 3    | `access`, `unavailable`                                         |
| 4    | `missing`, `ambiguous`                                          |
| 5    | `conflict`                                                      |
| 6    | `verificationFailed` when a read-back contradicts the write     |
| 7    | `uncertain` after an unexplained save error or failed read-back |

The protocol also maps `noImage` to exit 4. A [missing photo](#pictures-and-vcards) is a successful read with `imageData` set to `null` in JSON when requested.

Catch `CardioError` in TypeScript and inspect `code` and the optional `details` object. Native errors can include `details.domain` and `details.nativeCode`. The library also reports `process`, `protocol`, `cancelled`, and `timeout`. Every method accepts `signal` and `timeoutMs` in its options.

**Check the current state before retrying a failed write.** Cardio verifies a save by reading the result back. A mismatch produces `verificationFailed`. An unexplained save error, a failed read-back, or an invalid write response can produce `uncertain`, which means the change may have gone through. If the library interrupts a write after starting the process, check `cause` for the underlying error. After a create, `error.details?.createdIdentifier` can help you find an unverified record.

Verification covers local identity, destination, and the requested properties or membership. Concurrent changes, account normalization, and remote sync can affect the result. Cardio doesn't retry or roll back writes.

## Bundling and the native protocol

By default, the library looks for `cardio-swift` next to the installed JavaScript file. If a bundler moves the library, ship `dist/cardio-swift` with your application and call `createClient('/absolute/path/to/cardio-swift')`. For the packaging, signing, and permission steps in an Electron app, see [Using Cardio in an Electron app](electron.md).

The [Node.js bridge](../src/bridge.ts) starts the binary directly for each operation. It sends contact data, search text, group names, and identifier lists on standard input. The library requires each search value, group name, and list entry to fit on one line. It buffers results in memory, so use `limit` and omit `images` for large searches.

The library passes `--protocol-v1` as the first argument. A JSON success has the form `{"version":1,"value":...}`. A binary result starts with `CARDIO/1` and a line feed, which the library removes. The regular CLI omits both success wrappers. Errors use the same [versioned JSON format](#errors-and-exit-codes) as `--json`. The library validates responses and reports mismatched property paths without including contact values.
