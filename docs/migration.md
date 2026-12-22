# Migrating from node-mac-contacts

[Cardio](../readme.md) uses named ESM imports. Import `{ contacts }` from `@kitschpatrol/cardio` and await each operation. Failed writes reject with a [`CardioError`](reference.md#errors-and-exit-codes).

| `node-mac-contacts`                                          | Cardio                                                                                                                                 |
| ------------------------------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------- |
| `getAuthStatus()`, `requestAccess()`                         | `await contacts.auth()` can prompt for access. Cardio has no separate status-only method. See [permissions](reference.md#permissions). |
| `getAllContacts(extras)`                                     | `await contacts.search()` returns all visible contacts with their standard fields.                                                     |
| `getContactsByName(name, extras)`                            | `await contacts.search({ name })` returns an array of matches.                                                                         |
| `addNewContact(data)`                                        | `await contacts.create(input)` returns the saved source card.                                                                          |
| `updateContact(data)`                                        | `await contacts.update(id, patch)` returns the saved source card. See [patches](reference.md#updating-a-card).                         |
| `deleteContact({ name })` or `deleteContact({ identifier })` | Inspect the matches first. `await contacts.delete(id)` deletes immediately and returns `{ changed: true }`.                            |
| `listener.setup/remove/isListening`, `contact-changed`       | Cardio has no change listener. Search again when you need fresh data.                                                                  |

## Reading contacts

Pass the name as a filter to keep the native name lookup. A plain string such as `contacts.search('Neilsen')` searches [across fields](reference.md#search-filters). You can read `middleName` and `jobTitle` without requesting extras.

If an existing consumer expects arrays of strings, map the fields it uses. This example drops labels and value identifiers and formats postal addresses for display.

```ts
import { contacts } from '@kitschpatrol/cardio'

const matches = await contacts.search({ name: 'Neilsen' })
const legacy = matches.map((person) => ({
  emailAddresses: person.emailAddresses.map((entry) => entry.value),
  firstName: person.givenName ?? '',
  identifier: person.identifier,
  jobTitle: person.jobTitle ?? '',
  lastName: person.familyName ?? '',
  middleName: person.middleName ?? '',
  phoneNumbers: person.phoneNumbers.map((entry) => entry.value),
  postalAddresses: person.postalAddresses.map(({ value }) =>
    [value.street, value.city, value.state, value.postalCode, value.country]
      .filter(Boolean)
      .join(', '),
  ),
}))
```

## Creating contacts

Use `givenName` and `familyName` in place of `firstName` and `lastName`. Wrap each phone number, email address, and postal address in an object with a `value` property and an optional `label`.

```ts
import type { CreateInput } from '@kitschpatrol/cardio'
import { contacts } from '@kitschpatrol/cardio'

const input: CreateInput = {
  birthday: { day: 29, month: 2, year: 2000 },
  familyName: 'Neilsen',
  givenName: 'Hildaur',
  phoneNumbers: [{ value: '+1 202-555-0101 ext. 22' }],
  postalAddresses: [{ value: { city: 'Portland', state: 'ME', street: '2 Main' } }],
}

await contacts.create(input, { dryRun: true })
```

- Split a `YYYY-MM-DD` birthday into numeric components. Omit the year if you don't know it.
- Use the original postal address components when possible. A formatted address can be ambiguous.
- Read `nickname`, `organizationName`, `departmentName`, `jobTitle`, and `middleName` directly. URLs, social profiles, and instant messages are [labeled values](reference.md#labeled-values).
- Replace the `contactImage` extra with `{ images: true }`. Read `imageData` as a `Uint8Array` or `undefined` if the card has no picture. The CLI and TypeScript API have no `contactThumbnailImage` equivalent. A Node.js `Buffer` works as a `Uint8Array` for writes.
- Contact notes require a separate entitlement from Apple and are unavailable in the bundled binary.

## Updating and deleting contacts

Use `{ dryRun: true }` to validate an update or deletion before saving. For [linked contacts](reference.md#linked-contacts-and-groups), choose a source card and pass its identifier with `{ source: true }`. To edit a single phone number or address, use that entry's identifier from the source card. Updates take [collection operations](reference.md#labeled-values) such as `add` and `replace`. A plain array works only on creation.

## Version differences

On the `node-mac-contacts` main branch, the [JavaScript entry point](https://github.com/codebytere/node-mac-contacts/blob/main/index.js) exports `getContactsByName`. The [type declarations](https://github.com/codebytere/node-mac-contacts/blob/main/index.d.ts) instead declare `getContactByName` returning `Promise<Contact>`. The [native implementation](https://github.com/codebytere/node-mac-contacts/blob/main/contacts.mm) returns synchronous arrays for lookups and booleans for writes. The published 1.7.2 package omits the declaration file and the `urlAddresses` extra available on the main branch.
