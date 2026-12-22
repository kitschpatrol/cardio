import ArgumentParser
import CardioCore
import Foundation

struct WriteOptions: ParsableArguments {
  @Flag(help: "Validate without saving.") var dryRun = false
  @OptionGroup var output: Output
}
struct Body: ParsableArguments {
  @Option(
    name: .customLong("set"),
    help: ArgumentHelp(
      "Set a text property. Repeat for more. Without it, stdin supplies a JSON object.",
      valueName: "field=value"))
  var assignments: [String] = []
  func read() throws -> Object {
    if assignments.isEmpty {
      let data = try standardInput("Pipe a JSON object on stdin or pass --set field=value.")
      guard let body = try? JSONSerialization.jsonObject(with: data) as? Object else {
        throw Failure(.invalidInput, "Expected a UTF-8 JSON object on stdin.")
      }
      return body
    }
    var body = Object()
    for assignment in assignments {
      // Only the first equals sign divides. A value may hold more.
      guard let split = assignment.firstIndex(of: "="), split != assignment.startIndex else {
        throw Failure(.invalidInput, "Write each --set as field=value.")
      }
      let key = String(assignment[..<split])
      let value = String(assignment[assignment.index(after: split)...])
      guard !value.isEmpty else {
        throw Failure(
          .invalidInput,
          "Give --set a value. To clear a property, pipe {\"\(key)\":{\"operation\":\"clear\"}}.",
          paths: [key])
      }
      guard body.updateValue(value, forKey: key) == nil else {
        throw Failure(.invalidInput, "Set each field once.", paths: [key])
      }
    }
    return body
  }
}
struct Create: Action {
  static let configuration = CommandConfiguration(
    abstract: "Create a card from `--set` values or JSON on stdin.",
    discussion: """
        cardio create --set givenName=Hildaur --set familyName=Neilsen --dry-run
        cardio create --container "$CONTAINER_ID" --dry-run < contact.json

      Remove `--dry-run` to save and print the new source card.
      """)
  @OptionGroup var body: Body
  @Option(
    help: ArgumentHelp(
      "Container for the new card. Defaults to the default container.", valueName: "id"))
  var container: String?
  @OptionGroup var options: WriteOptions
  func execute(_ store: Store) throws -> Any {
    try Directory(store).write(body.read(), container: container, dryRun: options.dryRun)
  }
}
struct Update: Action {
  static let configuration = CommandConfiguration(
    abstract: "Change selected properties of one card.",
    discussion: """
        cardio update "$ID" --set organizationName="Studio North" \\
          --set jobTitle=Director --dry-run

      To relabel an email address with `jq`, set `$VALUE_ID` to the address's
      value ID from `cardio get "$SOURCE_ID" --source`.

        jq -n --arg id "$VALUE_ID" \\
          '{emailAddresses: {update: [{identifier: $id, label: "work"}]}}' \\
          | cardio update "$SOURCE_ID" --source --dry-run

      Remove `--dry-run` to save and print the updated source card.
      """)
  @Argument(help: "Contact identifier.") var identifier: String
  @OptionGroup var body: Body
  @OptionGroup var level: Level
  @OptionGroup var options: WriteOptions
  func execute(_ store: Store) throws -> Any {
    try Directory(store).write(
      body.read(), id: identifier, source: level.source, dryRun: options.dryRun)
  }
}
struct Delete: Action {
  static let configuration = CommandConfiguration(
    abstract: "Delete one card.",
    discussion: """
      Deletes at once, without asking. Rehearse with `--dry-run`. A unified
      contact with several source cards is refused. Delete one of them with
      `--source`.
      """)
  @Argument(help: "Contact identifier.") var identifier: String
  @OptionGroup var level: Level
  @OptionGroup var options: WriteOptions
  func execute(_ store: Store) throws -> Any {
    try Directory(store).delete(identifier, source: level.source, dryRun: options.dryRun)
  }
}
