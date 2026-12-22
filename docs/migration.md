# Migrating from node-mac-contacts

[Cardio](../readme.md) uses named ESM imports. Import `{ cardio }` from `@kitschpatrol/cardio` and await each operation. Failed writes reject with a [`CardioError`](reference.md#errors-and-exit-codes).

In an Electron app, Cardio runs a separate executable instead of loading a native module. Follow [Using Cardio in an Electron app](electron.md) to ship it and to set up your app's Contacts permission.

| `node-mac-contacts`                                          | Cardio                                                                                                                               |
| ------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------ |
| `getAuthStatus()`, `requestAccess()`                         | `await cardio.auth()` can prompt for access. Cardio has no separate status-only method. See [permissions](reference.md#permissions). |
| `getAllContacts(extras)`                                     | `await cardio.search()` returns all visible contacts with their standard fields.                                                     |
| `getContactsByName(name, extras)`                            | `await cardio.search({ name })` returns an array of matches.                                                                         |
| `addNewContact(data)`                                        | `await cardio.create(input)` returns the saved source card.                                                                          |
| `updateContact(data)`                                        | `await cardio.update(id, patch)` returns the saved source card. See [patches](reference.md#updating-a-card).                         |
| `deleteContact({ name })` or `deleteContact({ identifier })` | Inspect the matches first. `await cardio.delete(id)` deletes immediately and returns `{ changed: true }`.                            |
| `listener.setup/remove/isListening`, `contact-changed`       | Cardio has no change listener. Search again when you need fresh data.                                                                |

## Reading contacts

Pass the name as a filter to keep the native name lookup. A plain string such as `cardio.search('Neilsen')` searches [across fields](reference.md#search-filters). You can read `middleName` and `jobTitle` without requesting extras.

Results differ from `getAllContacts` in ways that matter if you saved its output.

- Both libraries return unified contacts, so stored identifiers should still match. Compare the old and new sets once before deleting anything keyed on them.
- Cardio sorts results by identifier.
- A missing top-level text field is `undefined`, never an empty string. `node-mac-contacts` returned `''`.
- `node-mac-contacts` returned each postal address as text from Apple's `CNPostalAddressFormatter`. Cardio returns the components in `value` and the same text in `formatted`.
- `birthday` is an object with `day`, `month`, and `year`, and `year` is absent when unknown. `node-mac-contacts` returned a `YYYY-MM-DD` string converted through a time zone, so saved dates can be a day off. A birthday without a year has the year `0001`.
- Replace the `contactImage` extra with `{ images: true }`. Read `imageData` as a `Uint8Array`, or `undefined` if the card has no picture, where `node-mac-contacts` returned an empty `Buffer`. Cardio has no `contactThumbnailImage` equivalent.
- `search` also runs with `limited` access and returns only the contacts macOS shares with the host. `getAllContacts` returned an empty array unless access was `authorized`. If your code deletes records missing from the results, require `authorized`.

If an existing consumer expects arrays of strings, map the fields it uses. This example drops labels and value identifiers and keeps each postal address's formatted text.

```ts
import { cardio } from '@kitschpatrol/cardio'

const matches = await cardio.search({ name: 'Neilsen' })
const legacy = matches.map((person) => ({
  emailAddresses: person.emailAddresses.map((entry) => entry.value),
  firstName: person.givenName ?? '',
  identifier: person.identifier,
  jobTitle: person.jobTitle ?? '',
  lastName: person.familyName ?? '',
  middleName: person.middleName ?? '',
  phoneNumbers: person.phoneNumbers.map((entry) => entry.value),
  postalAddresses: person.postalAddresses.map((entry) => entry.formatted),
}))
```

## Creating contacts

Use `givenName` and `familyName` in place of `firstName` and `lastName`. Wrap each phone number, email address, and postal address in an object with a `value` property and an optional `label`.

```ts
import type { CreateInput } from '@kitschpatrol/cardio'
import { cardio } from '@kitschpatrol/cardio'

const input: CreateInput = {
  birthday: { day: 29, month: 2, year: 2000 },
  familyName: 'Neilsen',
  givenName: 'Hildaur',
  phoneNumbers: [{ value: '+1 202-555-0101 ext. 22' }],
  postalAddresses: [{ value: { city: 'Portland', state: 'ME', street: '2 Main' } }],
}

await cardio.create(input, { dryRun: true })
```

- Split a `YYYY-MM-DD` birthday into numeric components. Omit the year if you don't know it.
- Use the original postal address components when possible. A formatted address can be ambiguous.
- Read `nickname`, `organizationName`, `departmentName`, `jobTitle`, and `middleName` directly. URLs, social profiles, and instant messages are [labeled values](reference.md#labeled-values).
- Set a picture with `imageData`. A Node.js `Buffer` works as a `Uint8Array`.
- Contact notes require a separate entitlement from Apple and are unavailable in the bundled binary, even in apps distributed outside the App Store. See [contact notes access](notes-access.md).

## Updating and deleting contacts

Use `{ dryRun: true }` to validate an update or deletion before saving. For [linked contacts](reference.md#linked-contacts-and-groups), choose a source card and pass its identifier with `{ source: true }`. To edit a single phone number or address, use that entry's identifier from the source card. Updates take [collection operations](reference.md#labeled-values) such as `add` and `replace`. A plain array works only on creation.

## Version differences

On the `node-mac-contacts` main branch, the [JavaScript entry point](https://github.com/codebytere/node-mac-contacts/blob/main/index.js) exports `getContactsByName`. The [type declarations](https://github.com/codebytere/node-mac-contacts/blob/main/index.d.ts) instead declare `getContactByName` returning `Promise<Contact>`. The [native implementation](https://github.com/codebytere/node-mac-contacts/blob/main/contacts.mm) returns synchronous arrays for lookups and booleans for writes. The published 1.7.2 package omits the declaration file and the `urlAddresses` extra available on the main branch.
