import Contacts
import Foundation

func object(_ input: Any?, allowed: Set<String>) throws -> Object {
  guard let row = input as? Object, !row.isEmpty else { throw invalid() }
  let unknown = Set(row.keys).subtracting(allowed)
  guard unknown.isEmpty else {
    throw Failure(.unsupportedField, "Unknown input property.", paths: unknown.sorted())
  }
  return row
}
func label(_ input: Any?) throws -> String? {
  guard let input else { return nil }
  if let name = input as? String {
    switch name {
    case "home": return CNLabelHome
    case "work": return CNLabelWork
    case "other": return CNLabelOther
    case "mobile": return CNLabelPhoneNumberMobile
    case "main": return CNLabelPhoneNumberMain
    case "iPhone": return CNLabelPhoneNumberiPhone
    case "none": return nil
    default: throw invalid()
    }
  }
  return try string(object(input, allowed: ["custom"])["custom"])
}

/// A `format` adds read-only display text beside each value. Writes never take it.
func collection<T>(
  _ key: String, _ read: KeyPath<CNContact, [CNLabeledValue<T>]>,
  _ write: ReferenceWritableKeyPath<CNMutableContact, [CNLabeledValue<T>]>,
  encode: @escaping (T) -> Any, decode: @escaping (Any?) throws -> T,
  format: ((T) -> String)? = nil
) -> Field {
  typealias Entry = CNLabeledValue<T>
  return Field(
    key: key as CNKeyDescriptor,
    read: { contact in
      contact[keyPath: read].map { entry -> Object in
        var result: Object = ["identifier": entry.identifier, "value": encode(entry.value)]
        if let format { result["formatted"] = format(entry.value) }
        if let label = entry.label {
          result["label"] = label
          result["localizedLabel"] = Entry.localizedString(forLabel: label)
        }
        return result
      }
    },
    edit: { contact, input, creating in
      func additions(_ raw: Any?) throws -> [Entry] {
        guard let items = raw as? [Any] else { throw invalid() }
        return try items.map {
          let row = try object($0, allowed: ["label", "value"])
          return try Entry(label: label(row["label"]), value: decode(row["value"]))
        }
      }
      if creating {
        contact[keyPath: write] = try additions(input)
        return
      }
      let operations = try object(input, allowed: ["replace", "add", "remove", "update"])
      if let replacement = operations["replace"] {
        guard operations.count == 1 else { throw invalid() }
        contact[keyPath: write] = try additions(replacement)
        return
      }
      let original = contact[keyPath: read]
      var edits = [String: Object]()
      var removals = Set<String>()
      if let remove = operations["remove"] {
        guard let ids = remove as? [String], !ids.isEmpty, Set(ids).count == ids.count else {
          throw invalid()
        }
        removals = Set(ids)
      }
      if let update = operations["update"] {
        guard let items = update as? [Object], !items.isEmpty else { throw invalid() }
        for item in items {
          let row = try object(item, allowed: ["identifier", "label", "value"])
          let id = try string(row["identifier"])
          guard row.count > 1, edits[id] == nil, !removals.contains(id) else { throw invalid() }
          edits[id] = row
        }
      }
      let targets = removals.union(edits.keys)
      guard targets.isSubset(of: Set(original.map(\.identifier))) else {
        throw Failure(.conflict, "Stale value identifier. Refetch the source card.")
      }
      var entries = try original.compactMap { entry -> Entry? in
        if removals.contains(entry.identifier) { return nil }
        guard let edit = edits[entry.identifier] else { return entry }
        var result = entry
        if let input = edit["label"] { result = result.settingLabel(try label(input)) }
        if let value = edit["value"] { result = result.settingValue(try decode(value)) }
        return result
      }
      if let add = operations["add"] {
        let newEntries = try additions(add)
        guard !newEntries.isEmpty else { throw invalid() }
        entries += newEntries
      }
      contact[keyPath: write] = entries
    }, multiple: true)
}
