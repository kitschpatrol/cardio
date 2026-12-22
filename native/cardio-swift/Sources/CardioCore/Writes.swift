import Contacts
import Foundation
import ImageIO

extension Directory {
  func backing(_ id: String, source: Bool, keys: [CNKeyDescriptor]) throws -> (Card, String) {
    try check()
    guard !id.isEmpty else { throw invalid() }
    var target = id
    let locations: [String: String]
    if source {
      locations = try self.locations(of: [id])
    } else {
      // Linked cards have no direct lookup. Compare against every visible source ID.
      locations = try containersByID()
      let candidates = try sourceIDs(id, locations: locations)
      guard candidates.count == 1, let key = candidates.first else { throw ambiguous() }
      target = key
    }
    guard let account = locations[target] else {
      throw Failure(.missing, "Source card missing. Check cardio search --source.")
    }
    return (try ordered([target], source: true, keys: keys)[0], account)
  }
  func commit(_ change: Change, verify: (String) throws -> Object) throws -> Object {
    let id: String
    do { id = try store.save(change) } catch let failure as Failure { throw failure } catch {
      throw Failure.rejection(error)
        ?? Failure(.uncertain, "Save threw. Refetch before retrying.", cause: error)
    }
    do {
      try check()
      return try verify(id)
    } catch {
      var result: Failure
      if let failure = error as? Failure, failure.code == .verificationFailed {
        result = failure
      } else {
        result = Failure(
          .uncertain, "Could not verify the save. Refetch before retrying.", cause: error)
      }
      // This ID is only a lead for recovery. Ownership still requires a fresh read.
      switch change {
      case .add, .createGroup: result.createdIdentifier = id
      default: break
      }
      throw result
    }
  }
  func mismatch(_ paths: [String] = []) -> Failure {
    Failure(
      .verificationFailed,
      "Fresh state differs from the requested change. Inspect before retrying.", paths: paths)
  }
  public func write(
    _ body: Object, id: String? = nil, container: String? = nil, source: Bool = false,
    dryRun: Bool = false
  ) throws -> Object {
    try check()
    guard !body.isEmpty, id == nil || container == nil else { throw invalid() }
    let creating = id == nil
    let projection = try Projection(body.keys.filter { $0 != "imageData" })
    var keys = projection.keys
    if body["imageData"] != nil { keys.append(CNContactImageDataKey as CNKeyDescriptor) }
    let contact: CNMutableContact
    let destination: String
    let change: Change
    var before = Object()
    var previousImage: Data?
    if let id {
      let (card, account) = try backing(id, source: source, keys: keys)
      guard card.contact.areKeysAvailable(keys) else {
        throw Failure(.unavailable, "Required properties unavailable.", paths: body.keys.sorted())
      }
      before = try projection.render(card)
      if body["imageData"] != nil { previousImage = card.contact.imageData }
      guard let copy = card.contact.mutableCopy() as? CNMutableContact else { throw invalid() }
      contact = copy
      destination = account
      change = .update(card.id, copy)
    } else {
      destination = try self.destination(container)
      contact = CNMutableContact()
      change = .add(contact, destination)
    }
    for (key, input) in body {
      if key == "imageData" {
        if clear(input, creating) {
          contact.imageData = nil
        } else {
          guard let encoded = input as? String, let bytes = Data(base64Encoded: encoded),
            decodes(bytes)
          else {
            throw Failure(.invalidInput, "Supply a complete base64 image.", paths: [key])
          }
          contact.imageData = bytes
        }
        continue
      }
      guard let edit = projection.selected[key]?.edit else {
        throw Failure(
          .unsupportedField, "Property cannot be written.", paths: [key])
      }
      do { try edit(contact, input, creating) } catch let failure as Failure {
        throw Failure(failure.code, failure.message, paths: [key] + failure.paths)
      }
    }
    if dryRun { return ["dryRun": true] }
    let expected = try projection.render(Card(contact))
    let expectedImage = body["imageData"] == nil ? nil : contact.imageData
    return try commit(change) { savedID in
      let requested = detail + (body["note"] == nil ? [] : ["note"])
      let actual = try get(savedID, fields: requested, source: true)
      guard actual["containerIdentifier"] as? String == destination else {
        throw mismatch(["containerIdentifier"])
      }
      for key in projection.selected.keys {
        guard let want = expected[key], let got = actual[key],
          same(want, got, previous: before[key])
        else { throw mismatch([key]) }
      }
      if body["imageData"] != nil {
        let saved = try image(savedID, source: true)
        guard stored(saved, expected: expectedImage, previous: previousImage) else {
          throw mismatch(["imageData"])
        }
      }
      return actual
    }
  }
  public func delete(_ id: String, source: Bool = false, dryRun: Bool = false) throws -> Object {
    let (card, _) = try backing(id, source: source, keys: idKeys as [CNKeyDescriptor])
    guard let copy = card.contact.mutableCopy() as? CNMutableContact else { throw invalid() }
    if dryRun { return ["dryRun": true] }
    return try commit(.delete(card.id, copy)) { key in
      guard try store.fetch(.ids([key]), source: true, keys: idKeys as [CNKeyDescriptor]).isEmpty
      else { throw mismatch() }
      return ["changed": true]
    }
  }
}

private func decodes(_ bytes: Data) -> Bool {
  guard let image = CGImageSourceCreateWithData(bytes as CFData, nil) else { return false }
  return CGImageSourceGetStatus(image) == .statusComplete
    && CGImageSourceCreateImageAtIndex(image, 0, nil) != nil
}
/// An account may re-encode a picture. Different bytes pass only as a complete
/// image that replaced the previous one. Unchanged bytes mean the save had no effect.
private func stored(_ saved: Data?, expected: Data?, previous: Data?) -> Bool {
  if saved == expected { return true }
  guard let saved, expected != nil, saved != previous else { return false }
  return decodes(saved)
}
private func same(_ expected: Any, _ actual: Any, previous: Any?) -> Bool {
  guard let wanted = expected as? [Object], let found = actual as? [Object] else {
    return (expected as? NSObject)?.isEqual(actual) == true
  }
  let oldIDs = Set((previous as? [Object] ?? []).compactMap { $0["identifier"] as? String })
  return wanted.count == found.count
    && zip(wanted, found).allSatisfy { lhs, rhs in
      guard let id = lhs["identifier"] as? String else { return false }
      return (!oldIDs.contains(id) || rhs["identifier"] as? String == id)
        && lhs["label"] as? String == rhs["label"] as? String
        && (lhs["value"] as? NSObject)?.isEqual(rhs["value"]) == true
    }
}
