import Contacts

extension Directory {
  public func createGroup(_ name: String, container: String? = nil, dryRun: Bool = false) throws
    -> Object
  {
    let account = try destination(container)
    let change = Change.createGroup(try string(name), account)
    if dryRun { return ["dryRun": true] }
    return try commit(change) { id in
      let saved = try group(id)
      guard saved.name == name, saved.container == account else { throw mismatch() }
      return saved.json
    }
  }
  public func rename(_ id: String, to name: String, dryRun: Bool = false) throws -> Object {
    let target = try group(id)
    let change = Change.rename(target, try string(name))
    if dryRun { return ["dryRun": true] }
    return try commit(change) { key in
      let saved = try group(key)
      guard saved.name == name, saved.container == target.container else { throw mismatch() }
      return saved.json
    }
  }
  public func deleteGroup(_ id: String, dryRun: Bool = false) throws -> Object {
    let target = try group(id)
    if dryRun { return ["dryRun": true] }
    return try commit(.deleteGroup(target)) { key in
      guard try !groups().contains(where: { $0.id == key }) else { throw mismatch() }
      return ["changed": true]
    }
  }
  public func membership(
    _ id: String, contact: String, add: Bool, source: Bool = false, dryRun: Bool = false
  ) throws -> Object {
    let target = try group(id)
    let (card, account) = try backing(contact, source: source, keys: idKeys as [CNKeyDescriptor])
    guard target.container == account else {
      throw Failure(.conflict, "Choose a source card in the group's container.")
    }
    func contains() throws -> Bool {
      try store.fetch(.group(id), source: true, keys: idKeys as [CNKeyDescriptor]).contains {
        $0.id == card.id
      }
    }
    let present = try contains()
    if dryRun { return ["dryRun": true] }
    if present == add { return ["changed": false] }
    return try commit(.membership(target, card, add)) { _ in
      guard try group(id).container == account, try contains() == add,
        try locations(of: [card.id])[card.id] == account
      else { throw mismatch() }
      return ["changed": true]
    }
  }
}
