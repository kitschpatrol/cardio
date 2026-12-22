import ArgumentParser
import CardioCore
import Foundation

#if DEBUG
  let version = "dev"
#else
  // build.sh writes packageVersion to Version.swift from package.json.
  let version = packageVersion
#endif

/// The SDK passes this first. Results are then framed JSON.
let machine = CommandLine.arguments.dropFirst().first == "--protocol-v1"

struct Root: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "cardio", abstract: "Read and edit macOS Contacts.",
    discussion: """
      Start with `cardio auth`, which asks macOS for access.

        cardio search neilsen
        cardio get "$ID" --json
        cardio update "$ID" --set jobTitle=Director --dry-run

      `search` finds cards by text. `get`, `update` and `delete` take one
      exact identifier. A unified contact merges the source cards for one
      person. Each source card lives in one container.

      Pipe JSON to `create` or `update`, or use `--set` for text fields.
      Pass `--json` for scripts. Changes take effect immediately unless you
      use `--dry-run`.
      """, version: version,
    groupedSubcommands: [
      CommandGroup(
        name: "Contact",
        subcommands: [
          Search.self, Get.self, Me.self, Create.self, Update.self, Delete.self, Export.self,
        ]),
      CommandGroup(name: "Group and container", subcommands: [Groups.self, Containers.self]),
      CommandGroup(name: "Access", subcommands: [Auth.self]),
    ])
}
protocol Action: ParsableCommand {
  func execute(_ store: Store) throws -> Any
}
struct Output: ParsableArguments {
  @Flag(help: "Print results and errors as JSON.") var json = false
}
struct Level: ParsableArguments {
  @Flag(help: "Work with source cards instead of unified contacts.") var source = false
}
struct Pictures: ParsableArguments {
  @Flag(help: "Show picture sizes. With `--json`, include base64 data in `imageData`.")
  var images = false
}
struct Stamps: ParsableArguments {
  @Flag(
    help:
      "Show when each card was created and last changed, as `creationDate` and `modificationDate`.")
  var timestamps = false
}
struct Auth: Action {
  static let configuration = CommandConfiguration(
    abstract: "Ask macOS for Contacts access and show the result.",
    discussion: """
      macOS prompts only while access is undetermined. Once you have answered,
      this reports that answer. Change it in System Settings > Privacy &
      Security > Contacts.
      """)
  @OptionGroup var output: Output
  func execute(_ store: Store) throws -> Any {
    store.request()
    return store.access.rawValue
  }
}
struct Search: Action {
  static let configuration = CommandConfiguration(
    abstract: "Find contacts and show their standard fields.",
    discussion: """
      Without filters, search lists all visible unified contacts. Every
      filter you supply must match.

      Each word must occur in a text value on the card. Search ignores case
      and accents, skips labels and dates, and matches phone numbers by
      digits. A whole contact identifier also finds its card.

      `--name`, `--email` and `--phone` use Apple's lookups. Supply a word
      prefix in a name, a complete email address or a complete phone number.

        cardio search hildaur north
        cardio search --email hildaur@example.org
        cardio search --name nei --organization studio
        cardio search --sources-of "$ID" --container "$CONTAINER_ID"

      Results are sorted by identifier. Missing `--id` values are skipped.
      `--group`, `--container` and `--sources-of` return source cards and fail
      if the requested group, container or contact is missing.

      Each `-` takes one line of stdin in the order query, name, email, phone,
      organization. `--id -` takes the lines that remain, one identifier each.
      """)
  @Argument(help: "Text to find across fields, or `-` to read it from stdin.")
  var query: [String] = []
  @Option(help: "Name to look up by the start of its words, or `-` for stdin.")
  var name: String?
  @Option(
    help: ArgumentHelp("Whole email address to look up, or `-` for stdin.", valueName: "address"))
  var email: String?
  @Option(
    help: ArgumentHelp(
      "Whole phone number to look up, or `-` for stdin.", valueName: "number"))
  var phone: String?
  @Option(
    help: ArgumentHelp(
      "Text in an organization name or its phonetic spelling, or `-` for stdin.", valueName: "text")
  )
  var organization: String?
  @Option(
    name: .customLong("id"),
    help: ArgumentHelp(
      "Only this identifier. Repeat for more, or pass `-` to read them from stdin.",
      valueName: "id"))
  var identifiers: [String] = []
  @Option(help: ArgumentHelp("Only source cards in this group.", valueName: "id"))
  var group: String?
  @Option(help: ArgumentHelp("Only source cards in this container.", valueName: "id"))
  var container: String?
  @Option(
    name: .customLong("sources-of"),
    help: ArgumentHelp(
      "Only the source cards behind this contact, one or several.", valueName: "id"))
  var sourcesOf: String?
  @Option(help: "Return at most this many results. Must be a positive integer.") var limit: Int?
  @OptionGroup var pictures: Pictures
  @OptionGroup var stamps: Stamps
  @OptionGroup var level: Level
  @OptionGroup var output: Output
  func execute(_ store: Store) throws -> Any {
    // Words given apart are one query, so quotes are optional.
    let text = query.isEmpty ? nil : query.joined(separator: " ")
    let (texts, ids) = try piped([text, name, email, phone, organization], list: identifiers)
    return try Directory(store).search(
      Query(
        texts[0], name: texts[1], email: texts[2], phone: texts[3], organization: texts[4],
        ids: identifiers.isEmpty ? nil : ids, group: group, container: container,
        sourcesOf: sourcesOf),
      source: level.source, images: pictures.images, timestamps: stamps.timestamps, limit: limit)
  }
}
struct Get: Action {
  static let configuration = CommandConfiguration(
    abstract: "Show one card by its identifier.",
    discussion: """
      Takes an exact identifier, never search text, and fails if it is missing.
      For several cards, use `cardio search --id`.
      """)
  @Argument(help: "Contact identifier.") var identifier: String
  @OptionGroup var pictures: Pictures
  @OptionGroup var stamps: Stamps
  @OptionGroup var level: Level
  @OptionGroup var output: Output
  func execute(_ store: Store) throws -> Any {
    try Directory(store).get(
      identifier, source: level.source, images: pictures.images, timestamps: stamps.timestamps)
  }
}
struct Me: Action {
  static let configuration = CommandConfiguration(
    abstract: "Show your own card, if one is set.",
    discussion: "With `--json`, an unset Me card is `null`.")
  @OptionGroup var pictures: Pictures
  @OptionGroup var stamps: Stamps
  @OptionGroup var output: Output
  func execute(_ store: Store) throws -> Any {
    if let card = try Directory(store).me(images: pictures.images, timestamps: stamps.timestamps) {
      return card
    }
    // JSON prints null. A person gets a line that is not data.
    if !output.json && !machine { diagnose("No Me card is set.") }
    return NSNull()
  }
}
struct Containers: Action {
  static let configuration = CommandConfiguration(
    abstract: "List containers, the stores inside each account that hold cards.")
  @OptionGroup var output: Output
  func execute(_ store: Store) throws -> Any { try Directory(store).accounts().map(\.json) }
}
