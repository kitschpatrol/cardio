import CardioCore
import Contacts
import Foundation

public final class MemoryStore: Store {
  public var access: Access = .authorized
  public var cards = [String: Card]()
  public var locations = [String: String]()
  public var collections = [Group("team", "Team", "local")]
  public var members = [String: Set<String>]()
  public var saves = 0
  public var ignore = false
  public var beforeSave: Error?
  public var afterSave: Error?
  public var scans = 0
  public var normalize: ((MemoryStore, String) -> Void)?
  public var linked = [String: [String]]()
  /// The card that stands for the user, if any.
  public var me: String?
  /// Dates by source card. Nil stands for an AddressBook that would not open.
  public var stamps: [String: Timestamps]? = [
    "hildaur": Timestamps(
      creation: Date(timeIntervalSince1970: 1_255_648_368),
      modification: Date(timeIntervalSince1970: 1_724_939_631))
  ]
  public init() {
    let person = CNMutableContact()
    person.givenName = "Hildaur"
    person.familyName = "Neilsen"
    person.emailAddresses = [
      CNLabeledValue(label: "Project desk", value: "hildaur@example.org" as NSString)
    ]
    cards["hildaur"] = Card(person, id: "hildaur")
    locations["hildaur"] = "local"
  }
  public func request() { access = .authorized }
  public func accounts() -> [Account] {
    [Account("local", "Local", "local", true), Account("remote", "Remote", "cardDAV", false)]
  }
  public func groups() -> [Group] { collections }
  public func fetch(_ filter: Filter, source: Bool, keys: [CNKeyDescriptor]) throws -> [Card] {
    if case .me = filter { return me.flatMap { cards[$0] }.map { [$0] } ?? [] }
    if case .container = filter { scans += 1 }
    var results = Array(cards.values)
    if !source {
      for (key, links) in linked {
        results.removeAll { links.contains($0.id) }
        if let first = links.first, let person = cards[first] {
          results.append(Card(person.contact, id: key, links: links))
        }
      }
    }
    return results.filter { card in
      switch filter {
      case .ids(let ids): return ids.contains { source ? card.id == $0 : card.matches($0) }
      case .container(let id): return locations[card.id] == id
      case .group(let id): return members[id]?.contains(card.id) == true
      // These stand in for Apple's lookups. A name matches from the start of a
      // word, and an address or a number matches whole.
      case .name(let text):
        let contact = card.contact
        let words = [contact.givenName, contact.middleName, contact.familyName, contact.nickname]
          .flatMap { $0.split(whereSeparator: \.isWhitespace) }
        return text.split(whereSeparator: \.isWhitespace).allSatisfy { term in
          words.contains {
            $0.range(of: term, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil
          }
        }
      case .email(let text):
        return card.contact.emailAddresses.contains {
          ($0.value as String).lowercased() == text.lowercased()
        }
      case .phone(let text):
        let wanted = text.filter(\.isNumber)
        return card.contact.phoneNumbers.contains {
          let stored = $0.value.stringValue.filter(\.isNumber)
          // A country code on one side alone still matches, as Apple allows.
          return stored == wanted
            || (min(stored.count, wanted.count) >= 7
              && (stored.hasSuffix(wanted) || wanted.hasSuffix(stored)))
        }
      default: return true
      }
    }
  }
  public func container(of id: String) -> String? { locations[id] }
  public func timestamps(of ids: [String], unified: Bool) throws -> [String: Timestamps] {
    guard let stamps else { throw Failure(.unavailable, "AddressBook stand-in is closed.") }
    var result = [String: Timestamps]()
    for id in ids {
      let known = ((unified ? linked[id] : nil) ?? [id]).compactMap { stamps[$0] }
      if known.isEmpty { continue }
      result[id] = Timestamps(
        creation: known.compactMap(\.creation).min(),
        modification: known.compactMap(\.modification).max())
    }
    return result
  }
  public func save(_ change: Change) throws -> String {
    if let beforeSave { throw beforeSave }
    saves += 1
    let new = "new-\(saves)"
    if ignore {
      if case .update(let id, _) = change { return id }
      return new
    }
    var id = new
    switch change {
    case .add(let contact, let container):
      cards[id] = Card(contact, id: id)
      locations[id] = container
    case .update(let key, let contact):
      id = key
      cards[id] = Card(contact, id: id)
    case .delete(let key, _):
      id = key
      cards[id] = nil
      locations[id] = nil
    case .createGroup(let name, let container): collections.append(Group(id, name, container))
    case .deleteGroup(let group):
      id = group.id
      collections.removeAll { $0.id == id }
    case .rename(let group, let name):
      id = group.id
      collections.removeAll { $0.id == id }
      collections.append(Group(id, name, group.container))
    case .membership(let group, let card, let add):
      id = group.id
      if add { members[id, default: []].insert(card.id) } else { members[id]?.remove(card.id) }
    }
    normalize?(self, id)
    if let afterSave { throw afterSave }
    return id
  }
}
