import CardioCLI
import CardioCore
import Contacts
import Fixtures
import Foundation

// Only the offline executable can persist its synthetic state between processes.
struct Snapshot: Codable {
  var cards: [String: Data]
  var locations: [String: String]
  var groups: [[String]]
  var members: [String: Set<String>]
  var saves: Int
  init(_ store: MemoryStore) throws {
    cards = try store.cards.mapValues {
      try NSKeyedArchiver.archivedData(withRootObject: $0.contact, requiringSecureCoding: true)
    }
    locations = store.locations
    groups = store.collections.map { [$0.id, $0.name, $0.container] }
    members = store.members
    saves = store.saves
  }
  func load(_ store: MemoryStore) throws {
    store.locations = locations
    store.saves = saves
    store.collections = groups.map { Group($0[0], $0[1], $0[2]) }
    store.members = members
    store.cards.removeAll()
    for (id, data) in cards {
      guard
        let contact = try NSKeyedUnarchiver.unarchivedObject(ofClass: CNContact.self, from: data)
      else { throw CocoaError(.coderReadCorrupt) }
      store.cards[id] = Card(contact, id: id)
    }
  }
}
let memory = MemoryStore()
memory.me = ProcessInfo.processInfo.environment["CARDIO_FIXTURE_ME"]
let file = ProcessInfo.processInfo.environment["CARDIO_FIXTURE_FILE"].map {
  URL(fileURLWithPath: $0)
}
if let file, FileManager.default.fileExists(atPath: file.path) {
  try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: file)).load(memory)
}
runCLI { memory }
if let file { try JSONEncoder().encode(Snapshot(memory)).write(to: file, options: .atomic) }
