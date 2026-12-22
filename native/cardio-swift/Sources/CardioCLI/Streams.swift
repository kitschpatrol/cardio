import ArgumentParser
import CardioCore
import Foundation

/// Read standard input through the throwing API. The older accessors raise an
/// Objective-C exception on a closed descriptor.
func standardInput(_ hint: String = "Pipe a value on stdin.") throws -> Data {
  guard isatty(STDIN_FILENO) == 0 else { throw Failure(.invalidInput, hint) }
  do { return try FileHandle.standardInput.readToEnd() ?? Data() } catch {
    throw Failure(.invalidInput, "Cannot read standard input.", cause: error)
  }
}
private func standardText() throws -> String {
  guard let text = String(data: try standardInput(), encoding: .utf8) else {
    throw Failure(.invalidInput, "Expected UTF-8 input.")
  }
  return text
}
/// A lone dash stands for one value piped on stdin. Names can stay out of the
/// process list that way.
func piped(or value: String) throws -> String {
  guard value == "-" else { return value }
  var text = try standardText()
  if text.last?.isNewline == true { text.removeLast() }
  return text
}
/// A lone dash stands for identifiers piped on stdin, one per line.
func listed(_ identifiers: [String]) throws -> [String] {
  guard identifiers == ["-"] else { return identifiers }
  return try standardText().split(whereSeparator: \.isNewline).map(String.init)
}
/// Several values can share stdin. Each lone dash among `values` takes one
/// line, in order. A lone dash in `list` takes the lines that remain.
func piped(_ values: [String?], list: [String]) throws -> ([String?], [String]) {
  guard values.contains("-") || list.contains("-") else { return (values, list) }
  return try assign(try standardText(), to: values, list: list)
}
func assign(_ input: String, to values: [String?], list: [String]) throws -> ([String?], [String]) {
  let dashes = values.filter { $0 == "-" }.count
  let rest = list.filter { $0 == "-" }.count
  guard rest <= 1 else { throw Failure(.invalidInput, "Pass --id - once.") }
  var text = input
  // One line ending is one character here, whether LF or CRLF.
  if text.last?.isNewline == true { text.removeLast() }
  var lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(
    String.init)
  guard lines.count >= dashes, rest == 1 || lines.count == dashes else {
    throw Failure(.invalidInput, "Expected one line on stdin for each -.")
  }
  let texts = values.map { $0 == "-" ? lines.removeFirst() : $0 }
  return (texts, list.flatMap { $0 == "-" ? lines.filter { !$0.isEmpty } : [$0] })
}
struct FileOutput: ParsableArguments {
  @Option(help: "Write to a new file. Omit this option or pass `-` for stdout.")
  var output: String?
  @Flag(help: "Report errors as JSON.") var json = false
  func send(_ bytes: Data) throws {
    guard let output, output != "-" else {
      guard isatty(STDOUT_FILENO) == 0 else {
        throw Failure(.invalidInput, "Redirect stdout or pass --output FILE.")
      }
      if machine { try FileHandle.standardOutput.write(contentsOf: Data("CARDIO/1\n".utf8)) }
      try FileHandle.standardOutput.write(contentsOf: bytes)
      return
    }
    let fd = open(output, O_WRONLY | O_CREAT | O_EXCL, 0o600)
    guard fd >= 0 else {
      throw Failure(.invalidInput, "Cannot create output. Choose a new writable path.")
    }
    let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    do {
      try file.write(contentsOf: bytes)
      try file.close()
    } catch {
      unlink(output)
      throw error
    }
  }
}
struct Export: Action {
  static let configuration = CommandConfiguration(
    abstract: "Write cards as vCard data.",
    discussion: """
        cardio export "$FIRST_ID" "$SECOND_ID" --output cards.vcf

      Use a new file or pipe stdout to another command. Cardio refuses to
      print vCard data to a terminal. Apple chooses the vCard version and
      properties, so exports can omit data.
      """)
  @Argument(help: "Identifiers, or `-` to read one per line from stdin.") var identifiers: [String]
  @OptionGroup var level: Level
  @OptionGroup var file: FileOutput
  func execute(_ store: Store) throws -> Any {
    try file.send(Directory(store).export(listed(identifiers), source: level.source))
    return ()
  }
}
