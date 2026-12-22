# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

Entries are drafted with LLM assistance via [Chagent](https://github.com/kitschpatrol/chagent).

## [0.3.0] - 2026-12-22

### Added

- Added `--timestamps` to `search`, `get`, and `me` to show read-only `creationDate` and `modificationDate` fields. Unified contacts report the earliest creation and latest modification across linked cards. Source cards report their own dates.
- Added `{ timestamps: true }` to the TypeScript `search`, `get`, and `me` methods. `Card<O>` and the return type of `me` reflect the option. Dates are ISO 8601 strings in UTC or `null` in JSON and `Date` objects or `undefined` in TypeScript.

### Changed

- **Breaking:** **Breaking:** Custom implementations of the Swift `CardioCore.Store` protocol must now implement `timestamps(of:unified:)` and return `Timestamps` values keyed by card identifier.

### Documentation

- Updated the CLI help, native README, and API reference to cover timestamps, linked cards, missing dates, and the `unavailable` error when AddressBook cannot open.

### Maintenance

- Linked the native Swift package against Apple's deprecated AddressBook framework to read creation and modification dates that the Contacts framework doesn't expose.
- Added Swift and TypeScript tests for optional timestamps, linked cards, missing and malformed dates, AddressBook failures, CLI output, and result types. Extended the live read and write checks to verify timestamps.

## [0.2.0] - 2026-12-22

### Added

- Added a read-only `formatted` string alongside `value` on each postal address in JSON and TypeScript results. Apple formats the mailing address using `isoCountryCode` or the system region when the country code is absent.
- Exported `Card<O>` for typing cards returned by `get` and `search` according to the supplied options, including source cards and pictures.
- Exported `DateComponents`, `PostalAddress`, `SocialProfile`, and `InstantMessageAddress` for the values inside a contact.

### Changed

- **Breaking:** Renamed the library's `contacts` export to `cardio`. Update named imports to `import { cardio } from '@kitschpatrol/cardio'`.
- Updated the published TypeScript declarations to use named return types for client methods, including `Access`, `Container[]`, `Group[]`, and `Card<O>`.

### Fixed

- Fixed TypeScript response validation accepting empty strings in top-level contact text fields. Missing values remain `null` in JSON and `undefined` in TypeScript.

### Documentation

- Updated the README, API reference, migration examples, and development guide to use `cardio`. Documented the new result types, formatted postal addresses, and missing text values.
- Expanded the `node-mac-contacts` migration guide to compare identifiers, sorting, missing text, postal addresses, birthdays, pictures, and limited-access results. Added guidance on checking saved identifiers and permissions before deleting records.

### Maintenance

- Added Swift and TypeScript tests for country-specific address formatting, rejection of writes to `formatted`, empty-string responses, and the exported result types. Updated the live checks to use `cardio`.

## [0.1.0] - 2026-12-22

### Added

- Introduced `@kitschpatrol/cardio`, an ESM TypeScript library and bundled native Swift CLI for managing Apple Contacts on Apple silicon Macs running macOS 15 or later. The npm package requires Node.js `^24.16.0 || >=26.3.0`.
- Exported the promise-based `contacts` client and `createClient()` for specifying a custom executable path, with runtime response validation, cancellation via `AbortSignal`, configurable timeouts, and structured `CardioError` failures.
- Added `cardio auth` and `contacts.auth()` to request Contacts permission and report the authorization status. Other operations respect full or limited access without prompting.
- Added `search` to list visible unified contacts, `get` to retrieve a card by exact identifier, and `me` to read your own card when set.
- Added multiword search across contact fields that ignores case, accents, and phone number formatting. Combine name, email, phone, organization, identifier, group, and container filters, with `--limit` applied after sorting by identifier.
- Added `--sources-of` and `--source` to inspect and target individual cards behind linked contacts. Updates, deletions, and membership changes reject ambiguous targets.
- Added `create`, `update`, and `delete` to save changes directly to macOS Contacts. Creation and updates accept JSON on standard input or repeated `--set` assignments and return the saved source card. Deletion takes effect without confirmation.
- Exported `Contact`, `SavedContact`, `CreateInput`, `Patch`, and supporting types for names, organizations, birthdays with optional years, labeled contact details, postal addresses, profiles, and relationships.
- Added `clear` for removing optional fields and `add`, `update`, `remove`, and `replace` operations for labeled collections. Individual edits use value identifiers and support standard and custom labels.
- Added contact photo reads with `--images` or `images: true`, along with photo creation, replacement, and removal. Pictures use base64 in JSON and `Uint8Array` in TypeScript.
- Added `containers` to list account containers and identify the default destination. New contacts and groups can target a specific container with `--container`.
- Added `groups` and `contacts.groups` to list, create, rename, and delete groups and manage membership within a container. Deleting a group preserves its contacts.
- Added `--dry-run` and `dryRun: true` to validate contact and group changes without saving. Saved changes are read back for verification, with distinct errors for conflicts, mismatches, and uncertain outcomes.
- Added vCard export for one or more unified contacts or source cards in the requested order. The CLI writes to redirected standard output or a new file with `--output`, and `contacts.export()` returns a `Uint8Array`.
- Added human-readable contact details and tables, `--json` output with structured errors and distinct exit codes, and `-` to read search values, group names, and identifier lists from standard input.
- Exposed `CardioCore` as a Swift library with a `Directory` API, a `Store` protocol, and a `LiveStore` implementation backed by Apple's Contacts framework.

### Documentation

- Added npm, npx, and Homebrew installation instructions, permission guidance, TypeScript and shell examples, and a CLI reference generated from command help.
- Documented search filters, contact fields, linked cards, patches, error handling, and the native protocol, including restrictions on contact notes and potential loss of photos and custom properties during vCard export.
- Added a migration guide from `node-mac-contacts` with method mappings and examples for adapting contact data and write operations.
- Added a development guide covering local builds, offline and live testing, code signing, notarization, and releases.

### Maintenance

- Added offline Swift and Vitest suites using synthetic contacts, a fixture CLI, and a stand-in child process, plus coverage thresholds and separate live checks for authorized local accounts.
- Set up TypeScript and Swift builds, linting, macOS CI, documentation checks, scheduled dependency updates, and release tooling for signing, notarization, npm, Homebrew, and GitHub releases.

[0.1.0]: https://github.com/kitschpatrol/cardio/releases/tag/v0.1.0
[0.2.0]: https://github.com/kitschpatrol/cardio/compare/v0.1.0...v0.2.0
[0.3.0]: https://github.com/kitschpatrol/cardio/compare/v0.2.0...v0.3.0
