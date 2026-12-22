import ArgumentParser
import CardioCore
import Foundation

func jsonData(_ result: Any, pretty: Bool = false) throws -> Data {
  try JSONSerialization.data(
    withJSONObject: result,
    options: pretty
      ? [.sortedKeys, .fragmentsAllowed, .prettyPrinted] : [.sortedKeys, .fragmentsAllowed])
}
/// Results must arrive or fail the command. A lost write never exits zero.
func line(_ value: String) throws {
  do { try FileHandle.standardOutput.write(contentsOf: Data((value + "\n").utf8)) } catch {
    throw Failure(.unexpected, "Cannot write to standard output.", cause: error)
  }
}
/// Diagnostics are best effort.
func diagnose(_ value: String) {
  try? FileHandle.standardError.write(contentsOf: Data((value + "\n").utf8))
}
/// Keep each value on its own row and terminal control sequences inert. Joiners
/// and other format characters pass through, because scripts and emoji need them.
func safe(_ text: String) -> String {
  var result = String.UnicodeScalarView()
  for scalar in text.unicodeScalars {
    switch scalar.properties.generalCategory {
    case .control, .lineSeparator, .paragraphSeparator: result.append(" ")
    default: result.append(scalar)
    }
  }
  return String(result)
}
/// Terminal columns of one cell, counting each composed character once.
func columns(_ text: String) -> Int {
  text.reduce(0) { total, character in
    total + (character.unicodeScalars.map { max(0, Int(wcwidth(Int32($0.value)))) }.max() ?? 0)
  }
}
private func cell(_ value: Any?) throws -> String {
  guard let value, !(value is NSNull) else { return "" }
  if let text = value as? String { return safe(text) }
  return safe(String(decoding: try jsonData(value), as: UTF8.self))
}
/// The keys every row leads with, in this order. The rest follow by name.
private let leading = [
  "identifier", "name", "kind", "containerIdentifier", "displayName", "type", "isDefault",
]
/// One row as labelled lines. Each labeled entry shows its label, value and
/// value ID. A picture shows its size, never its bytes.
private func block(_ row: Object, _ keys: [String]) throws {
  for key in keys {
    guard let raw = row[key], !(raw is NSNull) else { continue }
    if key == "imageData", let encoded = raw as? String {
      try line("imageData  \(Data(base64Encoded: encoded)?.count ?? 0) bytes")
      continue
    }
    guard let entries = raw as? [Object] else {
      try line("\(key)  \(try cell(raw))")
      continue
    }
    for entry in entries {
      let label = entry["label"] as? String
      let display = entry["localizedLabel"] as? String
      let suffix = label == display ? "" : " (\(safe(label ?? "")))"
      try line(
        "\(key)  \(safe(display ?? label ?? "unlabeled"))\(suffix)  \(try cell(entry["value"]))")
      try line("  value ID  \(safe(entry["identifier"] as? String ?? ""))")
    }
  }
}
/// Print for a person. One object and every card read as labelled lines. Flat
/// rows such as groups read as a table, unless the terminal is too narrow for
/// one without breaking identifiers and composed characters apart.
func show(_ value: Any) throws {
  if let text = value as? String {
    try line(safe(text))
    return
  }
  let single = value as? Object
  guard let rows = single.map({ [$0] }) ?? (value as? [Object]) else {
    if !(value is NSNull) {
      try line(String(decoding: try jsonData(value, pretty: true), as: UTF8.self))
    }
    return
  }
  let present = Set(rows.flatMap(\.keys))
  let keys = leading.filter(present.contains) + present.subtracting(leading).sorted()
  if keys.isEmpty { return }
  let table = try rows.map { row in try keys.map { try cell(row[$0]) } }
  let terminal = isatty(STDOUT_FILENO) == 1
  var size = winsize()
  if terminal {
    _ = ioctl(STDOUT_FILENO, TIOCGWINSZ, &size)
    // Output is always UTF-8. The default C locale reports no width beyond ASCII.
    setlocale(LC_CTYPE, "UTF-8")
  }
  let cellWidth = (size.ws_col == 0 ? 80 : Int(size.ws_col)) / keys.count
  let blocks =
    single != nil || rows.contains { row in keys.contains { row[$0] is [Any] } }
    || (terminal
      && (cellWidth < 16 || table.contains { $0.contains { columns($0) + 2 > cellWidth } }))
  if blocks {
    for (index, row) in rows.enumerated() {
      if index > 0 { try line("") }
      try block(row, keys)
    }
    return
  }
  func tableLine(_ cells: [String]) -> String {
    guard terminal else { return cells.joined(separator: "\t") }
    return cells.map { cell in
      cell + String(repeating: " ", count: max(1, cellWidth - columns(cell)))
    }.joined()
  }
  try line(tableLine(keys))
  for cells in table { try line(tableLine(cells)) }
}
extension Failure.Code {
  var status: Int32 {
    switch self {
    case .invalidInput, .unsupportedField: 2
    case .access, .unavailable: 3
    case .missing, .ambiguous, .noImage: 4
    case .conflict: 5
    case .verificationFailed: 6
    case .uncertain: 7
    case .unexpected: 1
    }
  }
}
public func runCLI(_ factory: () -> Store) {
  signal(SIGPIPE, SIG_DFL)
  let arguments = Array(CommandLine.arguments.dropFirst(machine ? 2 : 1))
  let json = machine || arguments.prefix(while: { $0 != "--" }).contains("--json")
  if arguments.isEmpty && !machine {
    try? line("Cardio • macOS Contacts\nTry cardio auth, cardio search neilsen or cardio --help.")
    return
  }
  do {
    // A machine caller always names a command, so none is an error rather than a greeting.
    if arguments.isEmpty { throw Failure(.invalidInput, "Supply a command.") }
    var parsed: ParsableCommand
    do { parsed = try Root.parseAsRoot(arguments) } catch {
      if Root.exitCode(for: error) == .success { Root.exit(withError: error) }
      if !json {
        diagnose(Root.fullMessage(for: error))
        exit(Failure.Code.invalidInput.status)
      }
      throw Failure(.invalidInput, "Invalid arguments. Run cardio --help.")
    }
    guard let command = parsed as? Action else {
      do { try parsed.run() } catch { Root.exit(withError: error) }
      return
    }
    let value = try command.execute(factory())
    if value is Void { return }
    if json {
      let output: Any = machine ? ["version": 1, "value": value] as Object : value
      try line(String(decoding: try jsonData(output), as: UTF8.self))
    } else {
      try show(value)
    }
  } catch {
    let failure = Failure.translate(error)
    if json, let data = try? JSONEncoder().encode(failure) {
      diagnose("{\"version\":1,\"error\":\(String(decoding:data,as:UTF8.self))}")
    } else {
      if let id = failure.createdIdentifier {
        diagnose("Inspect reported creation ID \(safe(id))")
      }
      diagnose(
        "\(failure.code.rawValue) — \(failure.message) \(safe(failure.paths.joined(separator:", ")))"
      )
    }
    exit(failure.code.status)
  }
}
