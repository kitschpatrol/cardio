import Contacts
import Foundation

let idKeys: [String] = [CNContactIdentifierKey]
struct Projection {
  let selected: [String: Field]
  var keys: [CNKeyDescriptor] { (idKeys as [CNKeyDescriptor]) + selected.values.map(\.key) }
  init(_ names: [String]) throws {
    let available = fields
    var selected = [String: Field]()
    for name in names where name != "identifier" {
      guard let field = available[name] else {
        throw Failure(
          .unsupportedField, "Unknown property. The readme lists their names.", paths: [name])
      }
      if name == "note" && !notesAllowed() {
        throw Failure(
          .unavailable,
          "The note field requires Apple's separate com.apple.developer.contacts.notes entitlement.",
          paths: [name])
      }
      selected[name] = field
    }
    self.selected = selected
  }
  func render(_ card: Card) throws -> Object {
    var row: Object = ["identifier": card.id]
    for (name, field) in selected {
      guard card.contact.areKeysAvailable([field.key]) else {
        throw Failure(.unavailable, "Requested property unavailable.", paths: [name])
      }
      row[name] = field.read(card.contact)
    }
    return row
  }
}

/// What a search is narrowed by. Every condition given must hold.
public struct Query {
  /// Text to find anywhere on a card.
  public var text: String?
  /// A name, an email address or a phone number for Apple's own lookups.
  public var name, email, phone: String?
  /// Text to find in the organization name.
  public var organization: String?
  /// Only these identifiers. An empty list matches nothing.
  public var ids: [String]?
  /// A group and a container hold source cards, and so does the contact whose
  /// sources are asked for.
  public var group, container, sourcesOf: String?
  public init(
    _ text: String? = nil, name: String? = nil, email: String? = nil, phone: String? = nil,
    organization: String? = nil, ids: [String]? = nil, group: String? = nil,
    container: String? = nil, sourcesOf: String? = nil
  ) {
    self.text = text
    self.name = name
    self.email = email
    self.phone = phone
    self.organization = organization
    self.ids = ids
    self.group = group
    self.container = container
    self.sourcesOf = sourcesOf
  }
}

/// Properties whose text a search reads when no field is named. Labels,
/// value identifiers, dates and kinds stay out, so a word like work or person
/// does not match every card. A card's own identifier is matched whole,
/// separately, because every identifier shares an ending.
let searchable = detail.filter {
  !["birthday", "contactType", "dates", "imageDataAvailable", "nonGregorianBirthday"].contains($0)
}
private let phonePunctuation = Set(" +-().")
/// Digits with at most the punctuation a phone number is written with.
private func phoneLike(_ text: String) -> Bool {
  text.filter(\.isNumber).count >= 3
    && text.allSatisfy { $0.isNumber || phonePunctuation.contains($0) }
}
/// The text a rendered value holds. A labeled entry gives its value, never its
/// label or identifier.
private func strings(_ value: Any) -> [String] {
  if let text = value as? String { return [text] }
  if let entries = value as? [Object] {
    return entries.flatMap { strings($0["value"] ?? NSNull()) }
  }
  if let parts = value as? Object { return parts.values.flatMap(strings) }
  return []
}
/// Case and accents are ignored and the text may sit anywhere in a value. Every
/// word must appear somewhere. A phone number stays whole and matches on its
/// digits, however either side is punctuated.
func matches(_ row: Object, fields names: [String], text: String) -> Bool {
  let haystack = names.flatMap { strings(row[$0] ?? NSNull()) }
  let terms =
    phoneLike(text) ? [text] : text.split(whereSeparator: \.isWhitespace).map(String.init)
  return terms.allSatisfy { term in
    if haystack.contains(where: { $0.localizedStandardContains(term) }) { return true }
    guard phoneLike(term) else { return false }
    let digits = term.filter(\.isNumber)
    return haystack.contains { $0.filter(\.isNumber).contains(digits) }
  }
}

public struct Directory {
  let store: Store
  public init(_ store: Store) { self.store = store }
  public func check() throws {
    switch store.access {
    case .authorized, .limited: return
    case .undetermined: throw Failure(.access, "Run cardio auth first.")
    default:
      throw Failure(
        .access, "Check Contacts in System Settings > Privacy & Security for this terminal or IDE.")
    }
  }
  public func accounts() throws -> [Account] {
    try check()
    return try store.accounts()
  }
  public func groups() throws -> [Group] {
    try check()
    return try store.groups()
  }
  func destination(_ id: String?) throws -> String {
    guard let account = try accounts().first(where: { id == nil ? $0.isDefault : $0.id == id })
    else {
      throw Failure(.missing, "Unknown container. Check cardio containers.")
    }
    return account.id
  }
  public func group(_ id: String) throws -> Group {
    guard let group = try groups().first(where: { $0.id == id }) else {
      throw Failure(.missing, "Unknown group. Check cardio groups.")
    }
    return group
  }
  func ordered(_ ids: [String], source: Bool, keys: [CNKeyDescriptor]) throws -> [Card] {
    guard !ids.isEmpty, !ids.contains("") else { throw invalid() }
    let batch = try store.fetch(.ids(Array(Set(ids))), source: source, keys: keys)
    let index = Dictionary(grouping: batch, by: \.id)
    return try ids.map { id in
      let matches = index[id] ?? (source ? [] : batch.filter { $0.matches(id) })
      guard let card = matches.first else {
        throw Failure(.missing, "Identifier missing. Try cardio search --source.")
      }
      guard matches.count == 1 else { throw ambiguous() }
      return card
    }
  }
  func sourceIDs(_ id: String, locations: [String: String]) throws -> [String] {
    let unified = try ordered([id], source: false, keys: idKeys as [CNKeyDescriptor])[0]
    let candidates = locations.keys.filter { unified.matches($0) }.sorted()
    guard !candidates.isEmpty else { throw ambiguous() }
    return candidates
  }
  func ambiguous() -> Failure {
    Failure(
      .ambiguous,
      "More than one source card matches. Run cardio search --sources-of ID and pass one identifier with --source."
    )
  }
  func containersByID() throws -> [String: String] {
    var result = [String: String]()
    for account in try accounts() {
      for card in try store.fetch(
        .container(account.id), source: true, keys: idKeys as [CNKeyDescriptor])
      {
        guard result.updateValue(account.id, forKey: card.id) == nil else { throw ambiguous() }
      }
    }
    return result
  }
  /// Containers of source cards. A few resolve directly. More share one ID-only
  /// pass per container, which is also the fallback when a direct answer is missing.
  func locations(of ids: [String]) throws -> [String: String] {
    if ids.count <= 8 {
      var result = [String: String]()
      for id in Set(ids) { result[id] = try store.container(of: id) }
      if result.count == Set(ids).count { return result }
    }
    return try containersByID()
  }
  /// One card by its exact identifier. A missing identifier fails.
  public func get(
    _ id: String, fields names: [String] = detail, source: Bool = false, images: Bool = false,
    timestamps: Bool = false
  ) throws -> Object {
    try check()
    let projection = try Projection(names)
    return try render(
      ordered([id], source: source, keys: keys(projection, images: images)), projection,
      source: source, images: images, timestamps: timestamps)[0]
  }
  /// The Me card, or nil if none is set.
  public func me(images: Bool = false, timestamps: Bool = false) throws -> Object? {
    try check()
    let projection = try Projection(detail)
    return try render(
      store.fetch(.me, source: false, keys: keys(projection, images: images)), projection,
      source: false, images: images, timestamps: timestamps
    ).first
  }
  /// Cards that meet every condition, whole and sorted by identifier.
  public func search(
    _ query: Query = Query(), source: Bool = false, images: Bool = false,
    timestamps: Bool = false, limit: Int? = nil
  ) throws -> [Object] {
    try check()
    guard (limit ?? 1) > 0 else { throw Failure(.invalidInput, "Supply a limit above zero.") }
    let texts = [query.text, query.organization, query.name, query.email, query.phone]
    guard
      texts.allSatisfy({ $0?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != true }),
      query.ids?.contains("") != true
    else { throw Failure(.invalidInput, "Supply a nonempty value for each filter.") }
    let source = source || query.group != nil || query.container != nil || query.sourcesOf != nil
    var filters = [Filter]()
    // Every holder is checked before anything can return, so an unknown one always fails.
    if let id = query.sourcesOf {
      filters.append(.ids(try sourceIDs(id, locations: containersByID())))
    }
    let container = try query.container.map { try destination($0) }
    if let container { filters.append(.container(container)) }
    if let id = query.group { filters.append(.group(try group(id).id)) }
    if let ids = query.ids {
      if ids.isEmpty { return [] }
      filters.append(.ids(Array(Set(ids))))
    }
    if let text = query.name { filters.append(.name(text)) }
    if let text = query.email { filters.append(.email(text)) }
    if let text = query.phone { filters.append(.phone(text)) }
    // An identifier given as the text finds its card, as get would. Only the
    // whole identifier counts.
    let named = try query.text.map { text in
      Set(
        try store.fetch(
          .ids([text.trimmingCharacters(in: .whitespacesAndNewlines)]), source: source,
          keys: idKeys as [CNKeyDescriptor]
        ).map(\.id))
    }
    // Free text and the organization are matched here. Apple has lookups for
    // the other three, and no lookup that reads every property.
    let conditions: [(fields: [String], text: String, named: Set<String>)] = [
      query.text.map { (searchable, $0, named ?? []) },
      query.organization.map { (["organizationName", "phoneticOrganizationName"], $0, []) },
    ].compactMap { $0 }
    let projection = try Projection(detail)
    let wanted = keys(projection, images: images)
    let cards: [Card]
    if conditions.isEmpty && filters.count <= 1 && query.sourcesOf == nil && limit == nil {
      cards = try store.fetch(filters.first ?? .all, source: source, keys: wanted).sorted {
        $0.id < $1.id
      }
    } else {
      // Narrow, order and trim on the properties a condition reads. Only the
      // cards returned load everything.
      let scan = try Projection(Array(Set(conditions.flatMap(\.fields))))
      var candidates = try store.fetch(filters.first ?? .all, source: source, keys: scan.keys)
      for filter in filters.dropFirst() {
        let matching = Set(
          try store.fetch(filter, source: source, keys: idKeys as [CNKeyDescriptor]).map(\.id))
        candidates = candidates.filter { matching.contains($0.id) }
      }
      if !conditions.isEmpty {
        candidates = try candidates.filter { card in
          let row = try scan.render(card)
          return conditions.allSatisfy {
            $0.named.contains(card.id) || matches(row, fields: $0.fields, text: $0.text)
          }
        }
      }
      let ids = candidates.map(\.id).sorted().prefix(limit ?? .max)
      if ids.isEmpty { return [] }
      cards = try ordered(Array(ids), source: source, keys: wanted)
    }
    return try render(
      cards, projection, source: source, container: container, images: images,
      timestamps: timestamps)
  }
  func keys(_ projection: Projection, images: Bool) -> [CNKeyDescriptor] {
    projection.keys + (images ? [CNContactImageDataKey as CNKeyDescriptor] : [])
  }
  func render(
    _ cards: [Card], _ projection: Projection, source: Bool, container: String? = nil,
    images: Bool = false, timestamps: Bool = false
  ) throws -> [Object] {
    let mapping = try source && container == nil ? locations(of: cards.map(\.id)) : [:]
    let stamps = try timestamps ? store.timestamps(of: cards.map(\.id), unified: !source) : [:]
    return try cards.map { card in
      var row = try projection.render(card)
      row["kind"] = source ? "source" : "unified"
      if source {
        guard let account = container ?? mapping[card.id] else {
          throw Failure(.conflict, "Cannot confirm the container. Refetch.")
        }
        row["containerIdentifier"] = account
      }
      if images {
        guard card.contact.isKeyAvailable(CNContactImageDataKey) else {
          throw Failure(.unavailable, "Picture unavailable.", paths: ["imageData"])
        }
        row["imageData"] = card.contact.imageData?.base64EncodedString() ?? NSNull()
      }
      if timestamps {
        let stamp = stamps[card.id]
        row["creationDate"] = stamp?.creation?.formatted(.iso8601) ?? NSNull()
        row["modificationDate"] = stamp?.modification?.formatted(.iso8601) ?? NSNull()
      }
      return row
    }
  }
}
