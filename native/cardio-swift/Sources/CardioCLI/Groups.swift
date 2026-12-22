import ArgumentParser
import CardioCore

struct Groups: Action {
  static let configuration = CommandConfiguration(
    abstract: "List groups, or change them with a subcommand.",
    usage: """
      cardio groups [--json]
      cardio groups <subcommand>
      """,
    discussion: """
      A group belongs to one container and holds source cards from it. List its
      members with `cardio search --group "$GROUP_ID"`.
      """,
    subcommands: [Create.self, Rename.self, Delete.self, Add.self, Remove.self])
  @OptionGroup var output: Output
  func execute(_ store: Store) throws -> Any { try Directory(store).groups().map(\.json) }

  struct Create: Action {
    static let configuration = CommandConfiguration(abstract: "Create a group.")
    @Argument(help: "Name, or `-` to read it from stdin.") var name: String
    @Option(
      help: ArgumentHelp(
        "Container for the new group. Defaults to the default container.", valueName: "id"))
    var container: String?
    @OptionGroup var options: WriteOptions
    func execute(_ store: Store) throws -> Any {
      try Directory(store).createGroup(
        piped(or: name), container: container, dryRun: options.dryRun)
    }
  }
  struct Rename: Action {
    static let configuration = CommandConfiguration(abstract: "Rename a group.")
    @Argument(help: "Group identifier.") var group: String
    @Argument(help: "New name, or `-` to read it from stdin.") var name: String
    @OptionGroup var options: WriteOptions
    func execute(_ store: Store) throws -> Any {
      try Directory(store).rename(group, to: piped(or: name), dryRun: options.dryRun)
    }
  }
  struct Delete: Action {
    static let configuration = CommandConfiguration(
      abstract: "Delete a group and keep its cards.")
    @Argument(help: "Group identifier.") var group: String
    @OptionGroup var options: WriteOptions
    func execute(_ store: Store) throws -> Any {
      try Directory(store).deleteGroup(group, dryRun: options.dryRun)
    }
  }
  struct Membership: ParsableArguments {
    @Argument(help: "Group identifier.") var group: String
    @Argument(help: "Contact identifier.") var contact: String
    @OptionGroup var level: Level
    @OptionGroup var options: WriteOptions
    func change(_ store: Store, add: Bool) throws -> Any {
      try Directory(store).membership(
        group, contact: contact, add: add, source: level.source, dryRun: options.dryRun)
    }
  }
  struct Add: Action {
    static let configuration = CommandConfiguration(
      abstract: "Add a card to a group in the same container.")
    @OptionGroup var membership: Membership
    func execute(_ store: Store) throws -> Any { try membership.change(store, add: true) }
  }
  struct Remove: Action {
    static let configuration = CommandConfiguration(
      abstract: "Remove a card from a group without deleting it.")
    @OptionGroup var membership: Membership
    func execute(_ store: Store) throws -> Any { try membership.change(store, add: false) }
  }
}
